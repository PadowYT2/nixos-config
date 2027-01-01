{
  self,
  inputs,
  ...
}: {
  flake.nixosConfigurations.nimbus = inputs.nixpkgs.lib.nixosSystem {
    specialArgs = {inherit inputs;};
    modules = with self.nixosModules;
      [
        common
        remotebuild
        "${inputs.nixpkgs}/nixos/modules/profiles/qemu-guest.nix"
      ]
      ++ [
        (
          {keys, ...}: {
            system.stateVersion = "26.05";

            boot = {
              initrd.availableKernelModules = ["ata_piix" "uhci_hcd" "virtio_pci" "virtio_scsi" "ahci" "sr_mod" "virtio_blk"];
              kernelModules = ["tcp_bbr" "nf_conntrack"];
              extraModprobeConfig = ''
                options nf_conntrack hashsize=65536
              '';
              kernel.sysctl = {
                "net.core.default_qdisc" = "fq";
                "net.ipv4.tcp_congestion_control" = "bbr";

                "net.ipv4.ip_forward" = 1;
                "net.ipv6.conf.all.forwarding" = 1;
                "net.ipv4.tcp_max_syn_backlog" = 8192;
                "net.netfilter.nf_conntrack_max" = 262144;

                "net.ipv4.ip_local_port_range" = "16384 65535";
                "net.ipv4.tcp_tw_reuse" = 1;

                "net.core.rmem_default" = 4194304;
                "net.core.wmem_default" = 4194304;
                "net.ipv4.udp_rmem_min" = 1048576;
                "net.ipv4.udp_wmem_min" = 1048576;

                "net.core.rmem_max" = 16777216;
                "net.core.wmem_max" = 16777216;
                "net.ipv4.tcp_rmem" = "4096 87380 16777216";
                "net.ipv4.tcp_wmem" = "4096 65536 16777216";
              };
            };

            disko.devices = {
              disk.main = {
                device = "/dev/disk/by-path/pci-0000:0a:01.0-scsi-0:0:0:0";
                type = "disk";
                content = {
                  type = "gpt";
                  partitions = {
                    boot = {
                      size = "1M";
                      type = "EF02";
                    };

                    ESP = {
                      size = "1G";
                      type = "EF00";
                      content = {
                        type = "filesystem";
                        format = "vfat";
                        mountpoint = "/boot";
                        mountOptions = ["umask=0077"];
                      };
                    };

                    root = {
                      size = "100%";
                      content = {
                        type = "filesystem";
                        format = "ext4";
                        mountpoint = "/";
                      };
                    };
                  };
                };
              };
            };

            networking.hostName = "nimbus";

            systemd.network = {
              networks."10-ens3" = {
                matchConfig.Name = "ens3";
                address = ["162.141.92.187/24" "2a12:bec4:1821:491::a/64"];
                gateway = ["162.141.92.1"];
                routes = [
                  {
                    Destination = "2a12:bec4:1821::1/128";
                    Scope = "link";
                  }
                  {
                    Destination = "::/0";
                    Gateway = "2a12:bec4:1821::1";
                    Metric = 1024;
                  }
                ];
                linkConfig.RequiredForOnline = "routable";
              };

              links."10-ens3" = {
                matchConfig.MACAddress = "00:16:3E:00:22:5A";
                linkConfig = {
                  Name = "ens3";
                  MACAddressPolicy = "persistent";
                };
              };
            };

            services.caddy = {
              enable = true;
              openFirewall = true;
              virtualHosts = {
                "sof10.ru".extraConfig = ''
                  redir /map /map/ permanent

                  handle_path /map/* {
                    reverse_proxy http://lumina.proxied.host:26017
                  }

                  handle {
                    reverse_proxy http://lumina.proxied.host:26029
                  }
                '';

                "auth.sof10.ru".extraConfig = ''
                  reverse_proxy http://lumina.proxied.host:26056
                '';
              };
            };

            services.nginx = {
              enable = true;

              streamConfig = ''
                server {
                  listen 25565;
                  listen [::]:25565;
                  proxy_pass lumina.proxied.host:26053;
                  proxy_protocol on;
                }

                server {
                  listen 25565 udp reuseport;
                  listen [::]:25565 udp reuseport;
                  proxy_pass lumina.proxied.host:26007;
                  proxy_timeout 60s;
                }
              '';
            };

            networking.firewall = {
              allowedTCPPorts = [25565];
              allowedUDPPorts = [25565];
            };

            users.users.root.openssh.authorizedKeys.keys = with keys; [djoh];
          }
        )
      ];
  };
}
