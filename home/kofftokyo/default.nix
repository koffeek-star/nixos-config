{ config, username, ... }:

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

  programs.zsh = {
    enable = true;
    enableCompletion = true;
    autosuggestion.enable = true;
    syntaxHighlighting.enable = true;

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
