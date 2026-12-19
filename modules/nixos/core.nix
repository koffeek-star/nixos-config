{ pkgs, username, ... }:

{
  nix = {
    settings = {
      experimental-features = [
        "nix-command"
        "flakes"
      ];
      auto-optimise-store = true;
    };

    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 14d";
    };
  };

  # Required for NVIDIA drivers, Steam, and Antigravity.
  nixpkgs.config.allowUnfree = true;

  time.timeZone = "Asia/Yekaterinburg";

  i18n.defaultLocale = "en_US.UTF-8";
  i18n.extraLocaleSettings = {
    LC_ADDRESS = "ru_RU.UTF-8";
    LC_IDENTIFICATION = "ru_RU.UTF-8";
    LC_MEASUREMENT = "ru_RU.UTF-8";
    LC_MONETARY = "ru_RU.UTF-8";
    LC_NAME = "ru_RU.UTF-8";
    LC_NUMERIC = "ru_RU.UTF-8";
    LC_PAPER = "ru_RU.UTF-8";
    LC_TELEPHONE = "ru_RU.UTF-8";
    LC_TIME = "ru_RU.UTF-8";
  };

  services.xserver.xkb = {
    layout = "us,ru";
    options = "grp:alt_shift_toggle";
  };
  console.useXkbConfig = true;

  programs.zsh.enable = true;

  # Run unpatched Linux binaries (external MCP servers, extensions, local tools)
  programs.nix-ld.enable = true;

  security.polkit.enable = true;
  services.fstrim.enable = true;
  services.flatpak.enable = true;
  programs.localsend.enable = true;
  programs.gpu-screen-recorder.enable = true;

  zramSwap.enable = true;

  virtualisation.libvirtd.enable = true;
  programs.virt-manager.enable = true;

  users.users.${username} = {
    isNormalUser = true;
    description = username;
    shell = pkgs.zsh;
    extraGroups = [
      "wheel"
      "networkmanager"
      "video"
      "audio"
      "i2c" # Enables DDC external monitor brightness control in Serpantinum
      "gamemode" # Enables GameMode renice permissions
      "libvirtd"
    ];
  };

  environment.systemPackages = with pkgs; [
    git
    vim
    curl
    wget
    pciutils
    usbutils
    smartmontools
  ];
}
