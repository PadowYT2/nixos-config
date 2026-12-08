{
  config,
  inputs,
  pkgs,
  lib,
  ...
}: {
  systemd = {
    services.cheburcheck-monitor = {
      description = "Cheburcheck monitor";
      after = ["network-online.target"];
      wants = ["network-online.target"];

      serviceConfig = {
        Type = "oneshot";
        ExecStart = lib.getExe (pkgs.callPackage (inputs.self.outPath + "/packages/cheburcheck-monitor") {});
        EnvironmentFile = config.age.secrets."cheburcheck.environment".path;

        StateDirectory = "cheburcheck-monitor";
        TimeoutStartSec = "300";
        UMask = "0077";

        PrivateTmp = true;
        NoNewPrivileges = true;
        ProtectSystem = "strict";
        ProtectHome = "read-only";
        RestrictAddressFamilies = ["AF_UNIX" "AF_INET" "AF_INET6"];

        Environment = [
          "CHEBURCHECK_TARGETS=glacis.proxied.host,orion.proxied.host"
          "CHEBURCHECK_LOG_HOSTS=root@glacis.proxied.host,root@orion.proxied.host"
        ];
      };
    };

    timers.cheburcheck-monitor = {
      wantedBy = ["timers.target"];
      timerConfig = {
        OnBootSec = "2min";
        OnCalendar = "*:0/5";
        Persistent = true;
        AccuracySec = "30s";
        RandomizedDelaySec = "15s";
        Unit = "cheburcheck-monitor.service";
      };
    };
  };

  age.secrets = {
    "cheburcheck.environment" = {
      file = secrets/environment.age;
    };
  };
}
