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

    # Media & audio stack (playerctl is used by Hyprland media keybinds;
    # mpd and mpd-mpris are provided by their Home Manager services)
    playerctl
    mpc
    rmpc
    cava
    easyeffects
    pavucontrol
    spotify
    vlc
    obs-studio
    yt-dlp

    # Work, notes & communication
    obsidian
    libreoffice-fresh
    kdePackages.gwenview
    thunderbird
    discord

    # Games (Steam is enabled in modules/nixos/gaming.nix)
    prismlauncher
    heroic

    # Daily CLI & dev utilities
    gh
    jq
    fzf
    neovim
    nodejs
    python3
    # claude-code
    btop
    fastfetch
    ripgrep
    fd
    unzip
    p7zip
    wl-clipboard
  ];
}
