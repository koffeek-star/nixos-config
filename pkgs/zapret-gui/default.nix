{
  lib,
  runCommand,
  replaceVars,
  writeShellScriptBin,
  makeDesktopItem,
  python3,
  systemd,
  procps,
  quickshell,
  sing-box,
  defaultStrategy ? "general",
}:

let
  # real file (not a symlink) so the polkit rule can match its exact path
  ctl = runCommand "zapret-ctl" { } ''
    install -Dm755 ${
      replaceVars ./zapret-ctl.py {
        python = python3.interpreter;
        systemctl = "${systemd}/bin/systemctl";
        journalctl = "${systemd}/bin/journalctl";
        singbox = "${sing-box}/bin/sing-box";
        inherit defaultStrategy;
      }
    } $out/bin/zapret-ctl
  '';

  qml = replaceVars ./shell.qml { zapretCtl = "${ctl}/bin/zapret-ctl"; };

  desktop = makeDesktopItem {
    name = "zapret-gui";
    desktopName = "Zapret";
    comment = "Zapret DPI bypass and VPN control";
    exec = "zapret-gui";
    icon = "network-vpn";
    categories = [ "Network" ];
  };

  # toggles the window: second call closes it
  gui = (writeShellScriptBin "zapret-gui" ''
    if ${procps}/bin/pgrep -f -- "-p ${qml}" >/dev/null; then
      exec ${procps}/bin/pkill -f -- "-p ${qml}"
    fi
    exec ${lib.getExe quickshell} -p ${qml} "$@"
  '').overrideAttrs (old: {
    buildCommand = old.buildCommand + ''
      install -Dm644 ${desktop}/share/applications/zapret-gui.desktop $out/share/applications/zapret-gui.desktop
    '';
  });
in
{
  inherit ctl gui;
}
