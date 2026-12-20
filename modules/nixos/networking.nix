{ lib, ... }:

{
  networking.firewall.enable = true;
  # Note: Do NOT set `networking.firewall.checkReversePath` here because
  # `happ-nix` sets `checkReversePath = "loose"` (without mkDefault) when
  # `tunMode.enable = true`.

  # Happ proxy client with privileged `happd` daemon for TUN mode.
  # Autostart is disabled so `happd` only runs when started manually in GUI.
  programs.happ = {
    enable = true;
    tunMode.enable = true;
  };
  systemd.services.happd.wantedBy = lib.mkForce [ ];

  # Zapret2 + Flowseal strategies (avoid running simultaneously with active Happ TUN)
  services.zapret-discord-youtube = {
    enable = true;
    configName = "general (ALT)";
    testTools.enable = true;
  };
}
