{
  description = "NixOS configuration";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixpkgs-unstable";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

#    nur = {
#      url = "github:nix-community/NUR";
#      inputs.nixpkgs.follows = "nixpkgs";
#    };
  };

  outputs =
    inputs@{ nixpkgs, home-manager, sops-nix,  ... }:
    let
      allowUnfreePredicate = pkg: nixpkgs.lib.getName pkg == "antigravity-cli";
    in
    {
      homeConfigurations.portable = home-manager.lib.homeManagerConfiguration {
        pkgs = import nixpkgs {
          system = builtins.currentSystem;
          config = { inherit allowUnfreePredicate; };
        };
        modules = [
          ./dotfiles/portable/home-manager.nix
          {
            home.username = builtins.getEnv "DOTFILES_HOME_USER";
            home.homeDirectory = builtins.getEnv "DOTFILES_HOME_PATH";
            home.stateVersion = "26.05";
            home.sessionPath = [ "$HOME/.nix-profile/bin" ];
            programs.bash.enable = true;
          }
        ];
      };

      nixosConfigurations = {
        t14gen3 = nixpkgs.lib.nixosSystem {
          system = "x86_64-linux";
          modules = [
            ./configuration.nix
            #nur.modules.nixos.default
            sops-nix.nixosModules.sops
            home-manager.nixosModules.home-manager
            {
              nixpkgs.config = { inherit allowUnfreePredicate; };
              home-manager.useGlobalPkgs = true;
              home-manager.useUserPackages = true;
	      home-manager.sharedModules = [ sops-nix.homeManagerModules.sops ];
              home-manager.extraSpecialArgs = { inherit inputs; };
              home-manager.users.gorgonzola5000 = {
                imports = [ ./home.nix ];
                home.file.".config/mozilla/firefox/profiles.ini".force = true;
              };
            }
          ];
        };
      };
    };
}
