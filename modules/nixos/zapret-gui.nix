{ config, lib, pkgs, ... }:

let
  unit = "zapret-discord-youtube";
  stateDir = "/var/lib/${unit}";
  zapretGui = pkgs.callPackage ../../pkgs/zapret-gui {
    defaultStrategy = config.services.zapret-discord-youtube.configName;
  };
in
{
  environment.systemPackages = [
    zapretGui.ctl
    zapretGui.gui
  ];

  # Runtime-switchable strategy: the unit reads a generated config from stateDir
  # instead of the one baked into /nix/store (see pkgs/zapret-gui/zapret-ctl.py).
  systemd.services.${unit} = {
    environment.ZAPRET_CONFIG = "${stateDir}/config";
    preStart = lib.mkBefore "${zapretGui.ctl}/bin/zapret-ctl sync-config";
    serviceConfig.StateDirectory = unit;
    # boot start is handled by the autostart unit below so the GUI can toggle it
    wantedBy = lib.mkForce [ ];
  };

  # NixOS /etc/systemd is read-only, so `systemctl disable` can't work; use a flag file instead.
  systemd.services."${unit}-autostart" = {
    description = "Start zapret at boot unless disabled in zapret-gui";
    wantedBy = [ "multi-user.target" ];
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    unitConfig.ConditionPathExists = "!${stateDir}/no-autostart";
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${pkgs.systemd}/bin/systemctl start --no-block ${unit}.service";
    };
  };

  networking.firewall.trustedInterfaces = [ "tun1" ];

  # Lightweight sing-box VPN managed by zapret-gui (config.json is 0600 root-only).
  systemd.services.zapret-vpn = {
    description = "Lightweight sing-box VPN managed by zapret-gui";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    unitConfig.ConditionPathExists = "/var/lib/zapret-vpn/config.json";
    serviceConfig = {
      Type = "simple";
      StateDirectory = "zapret-vpn";
      StateDirectoryMode = "0755";
      WorkingDirectory = "/var/lib/zapret-vpn";
      ExecStart = "${lib.getExe pkgs.sing-box} run -D /var/lib/zapret-vpn -c /var/lib/zapret-vpn/config.json";
      Restart = "on-failure";
      RestartSec = 2;
    };
  };

  systemd.services.zapret-vpn-autostart = {
    description = "Start zapret-vpn at boot when enabled in zapret-gui";
    wantedBy = [ "multi-user.target" ];
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    unitConfig.ConditionPathExists = [
      "/var/lib/zapret-vpn/autostart"
      "/var/lib/zapret-vpn/config.json"
    ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${pkgs.systemd}/bin/systemctl start --no-block zapret-vpn.service";
    };
  };

  # Passwordless pkexec for wheel users, only for zapret-ctl and the strategy tester.
  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      if (action.id != "org.freedesktop.policykit.exec" || !subject.isInGroup("wheel") || !subject.local || !subject.active)
        return polkit.Result.NOT_HANDLED;
      var p = action.lookup("program");
      if (p == "${zapretGui.ctl}/bin/zapret-ctl" ||
          p == "/run/current-system/sw/bin/zapret-test-strategies" ||
          /^\/nix\/store\/[a-z0-9]{32}-zapret-test-strategies\/bin\/zapret-test-strategies$/.test(p))
        return polkit.Result.YES;
      return polkit.Result.NOT_HANDLED;
    });
  '';
}
