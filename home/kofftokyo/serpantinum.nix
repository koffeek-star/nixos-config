{ serpantinum, username, ... }:

{
  imports = [
    serpantinum.homeManagerModules.default
  ];

  # Note: Home Manager only writes ~/.config/serpantinum/settings.json if it
  # does not already exist, so tweaks made in Serpantinum's GUI persist.
  programs.serpantinum = {
    enable = true;
    systemd.enable = true;

    settings = {
      wallpaperDir = "/home/${username}/Pictures/Wallpapers";

      general = {
        autoUpdate = false; # Updates on NixOS are managed via `nix flake update serpantinum`
        weatherUnit = "metric";
        weatherInterval = 30;
        location = {
          city = "Yekaterinburg";
          timezone = "Asia/Yekaterinburg";
          latitude = 56.8389;
          longitude = 60.6057;
        };
      };

      theme = {
        fontFamily = "Adwaita Mono";
        borderRadius = 10;
        activePreset = "Matugen";
        matugen = true;
        mode = "dark";
      };

      notifications = {
        dnd = false;
        position = "top right";
        sound = true;
      };
    };
  };
}
