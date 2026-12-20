{ hostname, ... }:

{
  imports = [
    ./hardware-configuration.nix
    ../../modules/nixos/core.nix
    ../../modules/nixos/hardware.nix
    ../../modules/nixos/desktop.nix
    ../../modules/nixos/gaming.nix
    ../../modules/nixos/networking.nix
    ../../modules/nixos/zapret-gui.nix
  ];

  networking.hostName = hostname;

  boot.loader = {
    systemd-boot = {
      enable = true;
      configurationLimit = 10;
    };
    efi.canTouchEfiVariables = true;
  };

  # Keep the stateVersion that was set when NixOS was originally installed
  # on your machine. Do not blindly bump this after future upgrades.
  system.stateVersion = "26.11";
}
