{
  description = "NixOS configuration for kofftokyo (Hyprland + Serpantinum + NVIDIA RTX 4070)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Do NOT set `inputs.nixpkgs.follows` on serpantinum so its tested
    # quickshell / Rust dependencies stay intact.
    serpantinum.url = "github:ilyamiro/serpantinum";

    # Use the `release` branch (follows latest stable Happ release).
    happ-nix = {
      url = "github:d4hl/happ-nix/release";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    areofyl-fetch = {
      url = "github:areofyl/fetch";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    zapret-discord-youtube = {
      url = "github:kartavkun/zapret-discord-youtube";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    tg-ws-proxy-src = {
      url = "github:Flowseal/tg-ws-proxy";
      flake = false;
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      home-manager,
      serpantinum,
      happ-nix,
      zapret-discord-youtube,
      ...
    }@inputs:
    let
      system = "x86_64-linux";
      username = "kofftokyo";
      hostname = "nixos";
    in
    {
      nixosConfigurations.${hostname} = nixpkgs.lib.nixosSystem {
        inherit system;
        specialArgs = {
          inherit
            inputs
            serpantinum
            username
            hostname
            ;
        };

        modules = [
          ./hosts/${hostname}
          serpantinum.nixosModules.default
          happ-nix.nixosModules.default
          zapret-discord-youtube.nixosModules.default
          home-manager.nixosModules.home-manager
          {
            home-manager = {
              useGlobalPkgs = true;
              useUserPackages = true;
              backupFileExtension = "hm-backup";
              extraSpecialArgs = {
                inherit
                  inputs
                  serpantinum
                  username
                  hostname
                  ;
              };
              users.${username} = import ./home/${username};
            };
          }
        ];
      };
    };
}
