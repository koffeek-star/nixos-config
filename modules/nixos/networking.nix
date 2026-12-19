{ ... }:

{
  networking.firewall.enable = true;
  # Note: Do NOT set `networking.firewall.checkReversePath` here because
  # `happ-nix` sets `checkReversePath = "loose"` (without mkDefault) when
  # `tunMode.enable = true`.

  # Happ proxy client with privileged `happd` daemon for TUN mode.
  # Warning: `happd` runs as root; disable `tunMode.enable` if you only need SOCKS/HTTP proxy.
  programs.happ = {
    enable = true;
    tunMode.enable = true;
  };

  # Optional DPI bypass via zapret. Do not enable blindly alongside Happ TUN
  # mode without tuning `params` to avoid routing/filtering conflicts.
  # services.zapret = {
  #   enable = true;
  #   params = [
  #     "--dpi-desync=fake,disorder2"
  #     "--dpi-desync-ttl=5"
  #   ];
  # };
}
