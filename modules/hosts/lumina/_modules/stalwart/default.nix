{
  inputs,
  config,
  pkgs,
  lib,
  ...
}: let
  # TODO: nixos/nixpkgs#552103
  patchPkgs = inputs.nixpkgs.legacyPackages.x86_64-linux;
  patchedNixpkgs = (inputs.patcher.lib.forPkgs patchPkgs).tree {
    src = inputs.nixpkgs;
    patches = [
      (patchPkgs.fetchpatch {
        url = "https://github.com/NixOS/nixpkgs/pull/552103.diff";
        hash = "sha256-p3S035vcDYUY1PG1co24SzWgI6BAEGCik/h272Gem5Y=";
        includes = [
          "nixos/modules/services/mail/stalwart/default.nix"
          "nixos/modules/services/mail/stalwart/provision.nix"
          "nixos/modules/services/mail/stalwart/provision-check-sort.lua"
          "nixos/modules/services/mail/stalwart/stalwart.md"
        ];
      })
    ];
  };

  stalwart = import "${patchedNixpkgs}/nixos/modules/services/mail/stalwart";

  domains = [
    "proxied.host"
    "padow.dev"
    "padow.ru"
    "djoh.pw"
    "konyogony.dev"
    "wayclip.com"
    "wanivy.com"
    "tvrz.dev"
  ];

  variant = type: value: {"@type" = type;} // value;
  listener = name: protocol: bind: implicitTls: {
    inherit name protocol bind implicitTls;
  };
in {
  disabledModules = ["services/mail/stalwart.nix"];
  imports = [
    (lib.mirrorFunctionArgs stalwart (args: (stalwart args) // {meta = {};}))
    "${patchedNixpkgs}/nixos/modules/services/mail/stalwart/provision.nix"
  ];

  services.caddy.virtualHosts =
    lib.genAttrs (
      lib.concatMap (domain: [
        "ua-auto-config.${lib.removePrefix "mail." domain}"
        "autoconfig.${lib.removePrefix "mail." domain}"
        "autodiscover.${lib.removePrefix "mail." domain}"
        "mta-sts.${lib.removePrefix "mail." domain}"
      ])
      domains
      ++ ["mail.proxied.host"]
    ) (_: {
      extraConfig = ''
        reverse_proxy http://127.0.0.1:8025
      '';
    })
    // {
      "inbox.proxied.host".extraConfig = ''
        reverse_proxy http://127.0.0.1:7249
      '';
    };

  services.postgresql = {
    ensureDatabases = ["stalwart"];
    ensureUsers = [
      {
        name = "stalwart";
        ensureDBOwnership = true;
      }
    ];
  };

  services.redis.servers.stalwart = {
    enable = true;
    user = "stalwart";
    group = "stalwart";
  };

  systemd.services.stalwart = {
    serviceConfig.LogsDirectory = "stalwart";
    after = ["postgresql.service" "redis-stalwart.service"];
    requires = ["postgresql.service" "redis-stalwart.service"];
  };

  services.unbound = {
    enable = true;
    settings.server.port = 5335;
  };

  systemd.tmpfiles.rules = [
    "d /var/lib/bulwark 0700 bulwark bulwark -"
    "Z /var/lib/bulwark 0700 bulwark bulwark -"
  ];

  networking.firewall.allowedTCPPorts = [25 110 143 465 587 993 995 4190];

  services.stalwart = {
    enable = true;
    package = pkgs.stalwart_1;
    stateVersion = "26.11";

    url = "https://mail.proxied.host";

    settings = variant "PostgreSql" {
      host = "/run/postgresql";
      port = config.services.postgresql.settings.port;
      database = "stalwart";
      authUsername = "stalwart";
      authSecret = variant "None" {};
    };

    admin = {
      enable = true;
      username = "admin";
    };

    recovery = {
      enable = false;
      port = 8025;
    };

    credentials = {
      admin = config.age.secrets."stalwart.admin".path;
    };

    provision = {
      enable = true;
      urls = ["http://127.0.0.1:8025"];

      singletons = {
        SystemSettings = {
          defaultHostname = "mail.proxied.host";
          defaultDomainId = "#domain-proxied-host";
          proxyTrustedNetworks = [];
        };

        InMemoryStore = variant "Redis" {
          url = "unix://${config.services.redis.servers.stalwart.unixSocket}";
        };

        Http = {
          enableHsts = true;
          usePermissiveCors = true;
          clientIpSource = "xForwardedFor";
          forwardedHops = 1;
        };

        DnsResolver = variant "Custom" {
          servers = [
            {
              address = "127.0.0.1";
              port = 5335;
              protocol = "udp";
            }
            {
              address = "127.0.0.1";
              port = 5335;
              protocol = "tcp";
            }
          ];
        };

        SenderAuth = {
          dkimStrict = true;
          dmarcVerify = {
            match = [
              {
                "if" = "listener == 'smtp'";
                "then" = "strict";
              }
            ];
            "else" = "disable";
          };
        };

        MtaSts = {
          mode = "enforce";
          mxHosts = ["mail.proxied.host"];
        };

        MtaStageRcpt = {
          script = {"else" = "'noreply'";};
          allowRelaying = {
            match = [
              {
                "if" = "!is_empty(authenticated_as)";
                "then" = "true";
              }
            ];
            "else" = "false";
          };
        };

        ReportSettings = {
          outboundReportDomain = "proxied.host";
          inboundReportAddresses = ["postmaster@proxied.host" "dmarc-reports@proxied.host"];
        };

        SpamSettings = {
          scoreReject = 15;
        };

        SpamPyzor = {
          enable = true;
        };
      };

      objects = {
        SieveSystemScript = {
          reconcile = true;
          match = ["name"];
          objects = {
            noreply = {
              name = "noreply";
              isActive = true;
              contents = ''
                require ["envelope", "ereject", "subaddress"];

                if envelope :user :is "to" "no-reply" {
                  ereject "This address does not accept incoming mail.";
                }
              '';
            };
          };
        };

        DnsServer = {
          reconcile = true;
          match = ["description"];
          objects = builtins.listToAttrs (map (domain: {
              name = "cloudflare-${lib.replaceStrings ["."] ["-"] domain}";
              value = variant "Cloudflare" {
                description = "Cloudflare ${domain}";
                secret = variant "File" {
                  filePath = config.age.secrets."stalwart.domains.${lib.replaceStrings ["."] ["-"] domain}".path;
                };
              };
            })
            domains);
        };

        Tracer = {
          reconcile = true;
          match = ["level"];
          objects = {
            journal = variant "Journal" {
              enable = true;
              level = "info";
            };

            file-logger = variant "Log" {
              enable = true;
              path = "/var/log/stalwart";
              prefix = "stalwart.log";
              rotate = "hourly";
              ansi = true;
              multiline = false;
              level = "info";
            };
          };
        };

        MtaConnectionStrategy = {
          reconcile = true;
          match = ["name"];
          objects = {
            default = {
              name = "default";
              ehloHostname = "lumina.proxied.host";
            };
          };
        };

        AcmeProvider = {
          reconcile = true;
          match = ["directory"];
          objects = {
            acme-cloudflare = {
              directory = "https://acme-v02.api.letsencrypt.org/directory";
              challengeType = "Dns01";
              contact = ["postmaster@proxied.host"];
              renewBefore = "R23";
            };
          };
        };

        NetworkListener = {
          reconcile = true;
          match = ["name"];
          objects = {
            smtp = listener "smtp" "smtp" ["[::]:25"] false;
            submissions = listener "submissions" "smtp" ["[::]:465"] true;
            submission = listener "submission" "smtp" ["[::]:587"] false;
            imaps = listener "imaps" "imap" ["[::]:993"] true;
            imap = listener "imap" "imap" ["[::]:143"] false;
            pop3s = listener "pop3s" "pop3" ["[::]:995"] true;
            pop3 = listener "pop3" "pop3" ["[::]:110"] false;
            sieve = listener "sieve" "manageSieve" ["[::]:4190"] false;
            http = listener "http" "http" ["127.0.0.1:8025"] false;
          };
        };

        Domain = {
          reconcile = true;
          match = ["name"];
          objects = builtins.listToAttrs (map (domain: {
              name = "domain-${lib.replaceStrings ["."] ["-"] domain}";
              value = {
                name = domain;
                enable = true;
                catchAllAddress = null;
                reportAddressUri = "mailto:postmaster@proxied.host";
                subAddressing = variant "Enabled" {};

                dnsManagement = variant "Automatic" {
                  dnsServerId = "#cloudflare-${lib.replaceStrings ["."] ["-"] domain}";
                  publishRecords =
                    if domain == "proxied.host"
                    then ["mx" "dkim" "dmarc" "mtaSts" "tlsRpt" "caa" "autoConfig" "autoConfigLegacy" "autoDiscover" "tlsa"]
                    else ["mx" "dkim" "dmarc" "mtaSts" "tlsRpt" "caa" "autoConfig" "autoConfigLegacy" "autoDiscover"];
                };

                certificateManagement = variant "Automatic" {
                  acmeProviderId = "#acme-cloudflare";
                };

                dkimManagement = variant "Automatic" {
                  algorithms = ["Dkim1Ed25519Sha256" "Dkim1RsaSha256"];
                  selectorTemplate = "v{version}-{algorithm}-{date-%Y%m%d}";
                  rotateAfter = 90 * 24 * 60 * 60 * 1000;
                  retireAfter = 7 * 24 * 60 * 60 * 1000;
                  deleteAfter = 30 * 24 * 60 * 60 * 1000;
                };
              };
            })
            domains);
        };
      };
    };
  };

  virtualisation.arion.projects.bulwark.settings = {
    project.name = "bulwark";

    services = {
      bulwark.service = {
        user = "9998:9998";
        image = "ghcr.io/bulwarkmail/webmail:1.22.2";
        restart = "unless-stopped";

        environment = {
          APP_NAME = "mail.proxied.host";
          JMAP_SERVER_URL = "https://mail.proxied.host";
          SETTINGS_SYNC_ENABLED = "true";
          SESSION_SECRET_FILE = "/app/data/session_secret";
        };

        volumes = [
          "${config.age.secrets."bulwark.secret".path}:/app/data/session_secret:ro"
          "/var/lib/bulwark/settings:/app/data/settings"
          "/var/lib/bulwark/admin:/app/data/admin"
          "/var/lib/bulwark/admin-state:/app/data/admin-state"
          "/var/lib/bulwark/telemetry:/app/data/telemetry"
        ];

        ports = ["127.0.0.1:7249:3000"];
      };
    };
  };

  users = {
    users.bulwark = {
      isSystemUser = true;
      uid = 9998;
      group = "bulwark";
      home = "/var/lib/bulwark";
    };

    groups.bulwark = {
      gid = 9998;
    };
  };

  age.secrets = {
    "stalwart.admin" = {
      file = secrets/admin.age;
      owner = "stalwart";
      group = "stalwart";
    };

    "bulwark.secret" = {
      file = secrets/secret.age;
      owner = "bulwark";
      group = "bulwark";
    };

    "stalwart.domains.proxied-host" = {
      file = secrets/domains/proxied-host.age;
      owner = "stalwart";
      group = "stalwart";
    };

    "stalwart.domains.padow-dev" = {
      file = secrets/domains/padow-dev.age;
      owner = "stalwart";
      group = "stalwart";
    };

    "stalwart.domains.padow-ru" = {
      file = secrets/domains/padow-ru.age;
      owner = "stalwart";
      group = "stalwart";
    };

    "stalwart.domains.djoh-pw" = {
      file = secrets/domains/djoh-pw.age;
      owner = "stalwart";
      group = "stalwart";
    };

    "stalwart.domains.konyogony-dev" = {
      file = secrets/domains/konyogony-dev.age;
      owner = "stalwart";
      group = "stalwart";
    };

    "stalwart.domains.wayclip-com" = {
      file = secrets/domains/wayclip-com.age;
      owner = "stalwart";
      group = "stalwart";
    };

    "stalwart.domains.wanivy-com" = {
      file = secrets/domains/wanivy-com.age;
      owner = "stalwart";
      group = "stalwart";
    };

    "stalwart.domains.tvrz-dev" = {
      file = secrets/domains/tvrz-dev.age;
      owner = "stalwart";
      group = "stalwart";
    };
  };
}
