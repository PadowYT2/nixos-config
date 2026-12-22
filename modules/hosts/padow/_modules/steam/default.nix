{
  inputs,
  pkgs,
  ...
}: {
  imports = [inputs.millennium.nixosModules.default];

  boot.kernelModules = ["ntsync"];

  services.scx-loader = {
    enable = true;
    config.default_sched = "scx_lavd";
  };

  systemd.mounts = [
    {
      what = "/home/padow/.local/share/Steam/steamapps/compatdata_hot";
      where = "/media/storage/hot/SteamLibrary/steamapps/compatdata";
      type = "none";
      options = "bind";
      after = ["media-storage-hot.mount"];
      wantedBy = ["multi-user.target"];
    }
  ];

  fileSystems = {
    "/media/storage/hot" = {
      device = "/dev/disk/by-partlabel/storage-hot";
      fsType = "ntfs-3g";
      options = ["uid=1000" "gid=100" "umask=0022" "windows_names" "nofail" "x-gvfs-show"];
    };
  };

  environment.systemPackages = with pkgs; [
    (pkgs.writeShellScriptBin "truckersmp-cli" ''
      exec ${lib.getExe pkgs.steam-run} ${lib.getExe (pkgs.callPackage (inputs.self.outPath + "/packages/truckersmp-cli") {})} "$@"
    '')
    gale
  ];

  programs = {
    gamemode.enable = true;
    steam = {
      enable = true;
      extraPackages = with pkgs; [gamemode];
      extraCompatPackages = with pkgs; [proton-cachyos-bin];
    };
  };
}
