# ВАЖНО / IMPORTANT:
# Это заглушка (placeholder) для проверки структуры конфига.
# Перед первым `nixos-rebuild switch` обязательно замените этот файл на
# реальный `/etc/nixos/hardware-configuration.nix` с вашего ПК:
#
#   cp /etc/nixos/hardware-configuration.nix ~/nixos-config/hosts/nixos/hardware-configuration.nix
#   git add hosts/nixos/hardware-configuration.nix
#
# Replace this placeholder with your machine's `/etc/nixos/hardware-configuration.nix`
# before running `nixos-rebuild switch`.

{
  config,
  lib,
  modulesPath,
  ...
}:

{
  imports = [ (modulesPath + "/installer/scan/not-detected.nix") ];

  boot.initrd.availableKernelModules = [ ];
  boot.initrd.kernelModules = [ ];
  boot.kernelModules = [ ];
  boot.extraModulePackages = [ ];

  fileSystems."/" = {
    device = "/dev/disk/by-label/nixos";
    fsType = "ext4";
  };

  fileSystems."/boot" = {
    device = "/dev/disk/by-label/boot";
    fsType = "vfat";
    options = [
      "fmask=0077"
      "dmask=0077"
    ];
  };

  swapDevices = [ ];

  networking.useDHCP = lib.mkDefault true;

  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
  hardware.cpu.intel.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;
}
