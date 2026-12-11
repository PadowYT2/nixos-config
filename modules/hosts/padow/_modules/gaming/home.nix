{pkgs, ...}: {
  programs.steam = {
    millenniumConfig = {
      general.accentColor = "#256091";
      themes.conditions.adwaita-for-steam = {
        "Color theme" = "OLED";
        Font = "System";
        "Window controls layout" = "Windows";
      };
    };

    theme = pkgs.millenniumThemes.adwaita;

    plugins = with pkgs.millenniumPlugins; [
      extendium
      non-steam-playtimes
      recent-chats
    ];

    extensions = [
      {id = "cjpalhdlnbpafiamejdnhcphjbkeiagm";} # uBlock Origin
      {id = "kdbmhfkmnlmbkgbabkdealhhbfhlmmon";} # SteamDB
    ];
  };
}
