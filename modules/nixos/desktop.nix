{ pkgs, serpantinum, ... }:

let
  serpantinumSddmTheme = pkgs.runCommand "sddm-theme-material-you" { } ''
    mkdir -p "$out/share/sddm/themes"
    cp -r "${serpantinum.packages.${pkgs.stdenv.hostPlatform.system}.default}/share/serpantinum/config/sddm/themes/material-you" \
      "$out/share/sddm/themes/material-you"
  '';
in
{
  # Classic X11 SDDM greeter avoids Wayland greeter black-screen/resume glitches
  # on NVIDIA RTX 4070; Hyprland itself still runs on Wayland via UWSM.
  services.xserver.enable = true;
  services.displayManager.sddm = {
    enable = true;
    theme = "material-you";
  };
  services.displayManager.defaultSession = "hyprland-uwsm";

  # Hyprland compositor managed via UWSM for clean systemd user session targets
  programs.hyprland = {
    enable = true;
    withUWSM = true;
    xwayland.enable = true;
  };

  # Serpantinum system module (also enables Ski file manager & FileChooser portal,
  # i2c, power-profiles-daemon, PAM service, and nerd-fonts.iosevka)
  programs.serpantinum.enable = true;

  # Do NOT override xdg.portal.config.common."org.freedesktop.impl.portal.FileChooser"
  # so Ski keeps handling open/save dialogs.
  xdg.portal.extraPortals = [ pkgs.xdg-desktop-portal-gtk ];

  environment.systemPackages = with pkgs; [
    adw-gtk3
    qt6Packages.qt6ct
    serpantinumSddmTheme
  ];

  # Wayland + NVIDIA RTX 4070 session environment variables.
  # Note: GBM_BACKEND="nvidia-drm" is intentionally omitted globally because it
  # can crash Firefox. WLR_NO_HARDWARE_CURSORS is obsolete on modern Hyprland.
  environment.sessionVariables = {
    NIXOS_OZONE_WL = "1";
    MOZ_ENABLE_WAYLAND = "1";
    QT_QPA_PLATFORM = "wayland;xcb";
    QT_QPA_PLATFORMTHEME = "qt6ct";
    QT_WAYLAND_DISABLE_WINDOWDECORATION = "1";
    LIBVA_DRIVER_NAME = "nvidia";
    __GLX_VENDOR_LIBRARY_NAME = "nvidia";
    NVD_BACKEND = "direct";
  };

  fonts.packages = with pkgs; [
    adwaita-fonts
    nerd-fonts.jetbrains-mono
    nerd-fonts.iosevka
    noto-fonts
    noto-fonts-cjk-sans
    noto-fonts-color-emoji
  ];
}
