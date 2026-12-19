{ ... }:

{
  # Deploy Serpantinum's modular Lua layout for Hyprland (0.57+ on nixos-unstable).
  xdg.configFile = {
    "hypr/hyprland.lua".source = ./hyprland.lua;
    "hypr/config/variables.lua".source = ./config/variables.lua;
    "hypr/config/env.lua".source = ./config/env.lua;
    "hypr/config/autostart.lua".source = ./config/autostart.lua;
    "hypr/config/monitors.lua".source = ./config/monitors.lua;
    "hypr/config/settings.lua".source = ./config/settings.lua;
    "hypr/config/keybinds.lua".source = ./config/keybinds.lua;
  };
}
