{
  lib,
  python3Packages,
  gobject-introspection,
  wrapGAppsHook3,
  copyDesktopItems,
  makeDesktopItem,
  gtk3,
  libayatana-appindicator,
  wl-clipboard,
  xclip,
  src,
}:

python3Packages.buildPythonApplication {
  pname = "tg-ws-proxy";
  version = "git";
  pyproject = true;

  inherit src;

  build-system = with python3Packages; [
    hatchling
  ];

  nativeBuildInputs = [
    python3Packages.pythonRelaxDepsHook
    gobject-introspection
    wrapGAppsHook3
    copyDesktopItems
  ];

  pythonRelaxDeps = true;

  buildInputs = [
    gtk3
    libayatana-appindicator
  ];

  dependencies = with python3Packages; [
    certifi
    cryptography
    customtkinter
    h2
    httpx
    pillow
    psutil
    pygobject3
    pyperclip
    pystray
    tkinter
  ];

  dontWrapGApps = true;

  postInstall = ''
    cp icon.ico "$out/${python3Packages.python.sitePackages}/icon.ico"
  '';

  preFixup = ''
    makeWrapperArgs+=(
      "''${gappsWrapperArgs[@]}"
      --prefix PATH : "${lib.makeBinPath [ wl-clipboard xclip ]}"
      --set PYSTRAY_BACKEND appindicator
    )
  '';

  desktopItems = [
    (makeDesktopItem {
      name = "tg-ws-proxy";
      desktopName = "TG WS Proxy";
      comment = "Local MTProto WebSocket bridge proxy for Telegram Desktop";
      exec = "tg-ws-proxy-tray-linux";
      terminal = false;
      categories = [ "Network" ];
    })
  ];

  doCheck = false;

  meta = {
    description = "Local MTProto proxy server for partial bypassing of Telegram loading";
    homepage = "https://github.com/Flowseal/tg-ws-proxy";
    license = lib.licenses.mit;
    mainProgram = "tg-ws-proxy-tray-linux";
    platforms = lib.platforms.linux;
  };
}
