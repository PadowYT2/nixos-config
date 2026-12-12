{
  inputs,
  pkgs,
  lib,
  ...
}: {
  imports = [inputs.prismnix.homeModules.default];

  # prismnix sets this for no reason
  nixpkgs.overlays = lib.mkForce null;

  programs = {
    steam = {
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

    prismlauncher = {
      enable = true;

      instances = {};

      config = {
        theme = pkgs.writeTextDir "theme.json" (builtins.toJSON {
          name = "Tokyo Night Dark";
          widgets = "Fusion";
          colors = {
            Window = "#08080b";
            WindowText = "#a9b1d6";
            Base = "#0a0a0d";
            AlternateBase = "#1e202e";
            ToolTipBase = "#1e202e";
            ToolTipText = "#a9b1d6";
            Text = "#a9b1d6";
            Button = "#14141a";
            ButtonText = "#a9b1d6";
            BrightText = "#c0caf5";
            Highlight = "#515c7e";
            HighlightedText = "#a9b1d6";
            Link = "#7aa2f7";
            fadeAmount = 0.5;
            fadeColor = "#363b54";
          };
          logColors = {
            Message = "#a9b1d6";
            Launcher = "#bb9af7";
            Debug = "#41a6b5";
            Warning = "#e0af68";
            Error = "#db4b4b";
            Fatal = "#f7768e";
            FatalHighlight = "#1a0d12";
          };
        });
        iconTheme = "breeze_dark";
        cmd.wrapper = [(lib.getExe pkgs.gamemode)];
        java = {
          path = lib.getExe pkgs.temurin-bin-25;
          mem = {
            min = 4096;
            max = 16384;
          };
        };
      };

      updater.onActivation = "never";
    };
  };
}
