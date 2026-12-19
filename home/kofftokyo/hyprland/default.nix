{ config, username, ... }:

let
  # Assumes the repo lives at ~/nixos-config (matching shellAliases and README.md).
  hyprDir = "${config.home.homeDirectory}/nixos-config/home/${username}/hyprland";
  link = path: config.lib.file.mkOutOfStoreSymlink "${hyprDir}/${path}";
in
{
  # Live-editable symlinks for Serpantinum's modular Lua layout (Hyprland 0.57+).
  xdg.configFile = {
    "hypr/hyprland.lua".source = link "hyprland.lua";
    "hypr/config/variables.lua".source = link "config/variables.lua";
    "hypr/config/env.lua".source = link "config/env.lua";
    "hypr/config/autostart.lua".source = link "config/autostart.lua";
    "hypr/config/monitors.lua".source = link "config/monitors.lua";
    "hypr/config/settings.lua".source = link "config/settings.lua";
    "hypr/config/keybinds.lua".source = link "config/keybinds.lua";
  };
}
