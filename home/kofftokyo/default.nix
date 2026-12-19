{ username, ... }:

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
    # Uncomment and fill in your identity:
    # settings.user = {
    #   name = "Your Name";
    #   email = "you@example.com";
    # };
  };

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
