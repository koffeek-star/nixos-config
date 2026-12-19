{
  config,
  lib,
  pkgs,
  ...
}:

{
  # Firmware for Wi-Fi, Bluetooth, and Intel CPU microcode
  hardware.enableRedistributableFirmware = true;
  hardware.cpu.intel.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;

  # Thermal management for Intel Core i5-13600K (Raptor Lake)
  services.thermald.enable = true;

  # Default kernel on nixos-unstable is Linux 6.18 LTS (good Raptor Lake
  # support and reliable NVIDIA module compatibility). Uncomment below only
  # if you explicitly want the latest mainline kernel:
  # boot.kernelPackages = pkgs.linuxPackages_latest;

  # NVIDIA RTX 4070 (Ada Lovelace) with open kernel modules
  services.xserver.videoDrivers = [ "nvidia" ];

  hardware.graphics = {
    enable = true;
    enable32Bit = true;
    extraPackages = with pkgs; [
      nvidia-vaapi-driver
    ];
  };

  hardware.nvidia = {
    modesetting.enable = true;
    open = true;
    powerManagement.enable = true;
    powerManagement.finegrained = false;
    nvidiaSettings = true;
    package = config.boot.kernelPackages.nvidiaPackages.stable;
  };

  # PipeWire audio (compatible with serpantinum.nixosModules.default mkDefault)
  security.rtkit.enable = true;
  services.pulseaudio.enable = false;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
    wireplumber = {
      enable = true;
      # Prevent AirPods Pro from auto-switching to HFP/HSP headset mode (keeps AAC)
      extraConfig."51-bluez-no-autoswitch" = {
        "wireplumber.settings" = {
          "bluetooth.autoswitch-to-headset-profile" = false;
        };
      };
    };
  };

  # Printing (Pantum)
  services.printing = {
    enable = true;
    drivers = [ pkgs.pantum-driver ];
  };

  # RGB & monitoring tools.
  # Note: openlinkhub has no built-in NixOS service module yet; the package is
  # installed for manual/systemd setup if you use Corsair Link hardware.
  services.hardware.openrgb.enable = true;
  environment.systemPackages = with pkgs; [
    openlinkhub
    nvtopPackages.nvidia
  ];

  # Wi-Fi & Bluetooth
  networking.networkmanager.enable = true;
  hardware.bluetooth = {
    enable = true;
    powerOnBoot = true;
  };
}
