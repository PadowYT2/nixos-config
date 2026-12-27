{
  inputs,
  config,
  pkgs,
  lib,
  ...
}: {
  imports = [inputs.wl-mouse.nixosModules.default];

  boot.kernelModules = ["uhid"];

  systemd.services.wlmouse-battery = {
    description = "Virtual UPower battery for WLMOUSE";
    wantedBy = ["multi-user.target"];
    after = ["systemd-udevd.service"];
    serviceConfig = {
      ExecStart = "${lib.getExe pkgs.python3} ${./wlmouse-battery.py}";
      Environment = [
        "WL_MOUSE_BIN=${lib.getExe config.programs.wl-mouse.package}"
      ];
      Restart = "always";
      RestartSec = 5;
    };
  };

  programs.wl-mouse.enable = true;
}
