{ config, inputs, pkgs, username, ... }:

let
  tgWsProxy = pkgs.callPackage ../../pkgs/tg-ws-proxy.nix {
    src = inputs.tg-ws-proxy-src;
  };
in
{
  imports = [
    ./packages.nix
    ./serpantinum.nix
    ./hyprland
  ];

  home = {
    username = username;
    homeDirectory = "/home/${username}";

    # Keep aligned with the initial install version; do not blindly bump later.
    stateVersion = "26.11";
  };

  home.pointerCursor = {
    package = pkgs.bibata-cursors;
    name = "Bibata-Modern-Classic";
    size = 24;
    gtk.enable = true;
    x11.enable = true;
  };

  programs.home-manager.enable = true;

  xdg.userDirs = {
    enable = true;
    createDirectories = true;
  };

  programs.git = {
    enable = true;
    settings.user = {
      name = "koffeek-star";
      email = "84628314+koffeek-star@users.noreply.github.com";
    };
  };

  services.hyprpolkitagent.enable = true;

  services.hypridle = {
    enable = true;
    settings = {
      general = {
        lock_cmd = "serpantinum lock";
        before_sleep_cmd = "loginctl lock-session";
        after_sleep_cmd = "hyprctl dispatch dpms on";
      };
      listener = [
        {
          timeout = 300; # 5 min: DPMS off to protect OLED panel
          on-timeout = "hyprctl dispatch dpms off";
          on-resume = "hyprctl dispatch dpms on";
        }
        {
          timeout = 600; # 10 min: lock session
          on-timeout = "loginctl lock-session";
        }
      ];
    };
  };

  services.mpd = {
    enable = true;
    musicDirectory = "${config.home.homeDirectory}/Music";
    network = {
      listenAddress = "127.0.0.1";
      port = 6600;
    };
    extraConfig = ''
      auto_update "yes"
      audio_output {
        type "pipewire"
        name "PipeWire Sound Server"
        mixer_type "software"
      }
      audio_output {
        type "fifo"
        name "Cava Visualizer"
        path "/tmp/mpd.fifo"
        format "44100:16:2"
      }
    '';
  };
  services.mpd-mpris.enable = true;

  # Patched areofyl/fetch with Nerd Font icons on the 5 info labels.
  home.packages = [
    (inputs.areofyl-fetch.packages.${pkgs.stdenv.hostPlatform.system}.default.overrideAttrs (old: {
      postPatch = (old.postPatch or "") + ''
        substituteInPlace fetch.c \
          --replace-fail 'add_info("OS",' 'add_info("󱄅 OS",' \
          --replace-fail 'add_info("Kernel",' 'add_info(" Kernel",' \
          --replace-fail 'add_info("GPU",' 'add_info("󰢮 GPU",' \
          --replace-fail 'add_info("CPU",' 'add_info(" CPU",' \
          --replace-fail 'add_info("Memory",' 'add_info("󰘚 Memory",'
      '';
    }))
    tgWsProxy
  ];

  systemd.user.services.tg-ws-proxy = {
    Unit = {
      Description = "TG WS Proxy tray client";
      After = [
        "graphical-session.target"
        "serpantinum.service"
      ];
      PartOf = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = "${tgWsProxy}/bin/tg-ws-proxy-tray-linux";
      Restart = "on-failure";
      RestartSec = "3s";
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  xdg.configFile."fetch/config".text = ''
    os
    kernel
    gpu
    cpu
    memory
    label_color=97
    separator=-
    shading_mode=sextants
    solid_edges=1
    size=2.0
    height=16
    spin=xy
    speed=1.0
  '';

  programs.zsh = {
    enable = true;
    enableCompletion = true;
    autosuggestion.enable = true;
    syntaxHighlighting.enable = true;

    oh-my-zsh = {
      enable = true;
      theme = "robbyrussell";
      plugins = [ "git" ];
    };

    history = {
      size = 10000;
      save = 10000;
      ignoreAllDups = true;
      share = true;
      append = true;
    };

    initContent = ''
      # Auto-list directory contents after cd
      cd() {
        builtin cd "$@" && ls
      }
    '';

    shellAliases = {
      rebuild = "sudo nixos-rebuild switch --flake ~/nixos-config#nixos";
      update = "nix flake update --flake ~/nixos-config && sudo nixos-rebuild switch --flake ~/nixos-config#nixos";
    };
  };

  # Note: Do NOT manage ~/.config/kitty/kitty.conf, ~/.config/gtk-3.0/gtk.css,
  # ~/.config/gtk-4.0/gtk.css, or ~/.config/qt6ct/qt6ct.conf as read-only
  # Home Manager symlinks here — Serpantinum's Matugen app-theming edits those
  # files live and warns if they are read-only links into /nix/store.
}
