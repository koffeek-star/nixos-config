{ pkgs, ... }:

{
  home.packages = with pkgs; [
    # Requested applications
    firefox
    telegram-desktop
    antigravity-ide-fhs # Antigravity IDE (FHS wrapper for extensions)
    antigravity-hub # Antigravity desktop app (`antigravity`)
    antigravity-cli # Antigravity CLI (`agy`)

    # Terminal (must be in user PATH on NixOS; Serpantinum only wraps it internally)
    kitty

    # Media & audio stack (playerctl is used by Hyprland media keybinds)
    playerctl
    mpd
    mpc
    rmpc
    cava
    easyeffects

    # Daily CLI utilities
    btop
    fastfetch
    ripgrep
    fd
    unzip
    p7zip
    wl-clipboard
  ];
}
