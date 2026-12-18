{
  inputs,
  pkgs,
  lib,
  ...
}: {
  boot.kernelModules = ["uhid"];

  environment.systemPackages = [
    inputs.wl-mouse.packages.${pkgs.stdenv.hostPlatform.system}.default
  ];

  systemd.services.wlmouse-battery = {
    description = "Virtual UPower battery for WLMOUSE";
    wantedBy = ["multi-user.target"];
    serviceConfig = {
      ExecStart = "${lib.getExe pkgs.python3} ${./wlmouse-battery.py}";
      Restart = "always";
      RestartSec = 5;
    };
  };
}
