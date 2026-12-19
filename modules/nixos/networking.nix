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

  # Zapret2 + Flowseal strategies (avoid running simultaneously with active Happ TUN)
  services.zapret-discord-youtube = {
    enable = true;
    configName = "general (ALT)";
    testTools.enable = true;
  };
}
