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
    inputs@{ self, nixpkgs, home-manager, sops-nix, ... }:
    let
      system = "x86_64-linux";
      allowUnfreePredicate =
        pkg:
        builtins.elem (nixpkgs.lib.getName pkg) [
          "antigravity-cli"
          "github-copilot-cli"
        ];
      pkgs = import nixpkgs {
        inherit system;
        config = { inherit allowUnfreePredicate; };
      };
      commonNixosModules = [
        ./configuration.nix
        home-manager.nixosModules.home-manager
        {
          nixpkgs.config = { inherit allowUnfreePredicate; };
          home-manager.useGlobalPkgs = true;
          home-manager.useUserPackages = true;
          home-manager.extraSpecialArgs = { inherit inputs; };
          home-manager.users.gorgonzola5000 = {
            imports = [ ./home.nix ];
            home.file.".config/mozilla/firefox/profiles.ini".force = true;
          };
        }
      ];
      vmConfig = self.nixosConfigurations.vm.config;
    in
    {
      packages.${system} = {
        openshell = pkgs.callPackage ./pkgs/openshell { };
        openshell-agent-image = import ./pkgs/openshell/agent-image.nix {
          inherit pkgs;
          lib = nixpkgs.lib;
        };
      };

      homeConfigurations.portable = home-manager.lib.homeManagerConfiguration {
        pkgs = import nixpkgs {
          system = builtins.currentSystem;
          config = { inherit allowUnfreePredicate; };
        };
        modules = [
          ./dotfiles/portable/home-manager.nix
          ./dotfiles/agents/home-manager.nix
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
          inherit system;
          modules = commonNixosModules ++ [
            ./hosts/t14gen3.nix
            #nur.modules.nixos.default
            sops-nix.nixosModules.sops
            {
              home-manager.sharedModules = [ sops-nix.homeManagerModules.sops ];
            }
          ];
        };

        vm = nixpkgs.lib.nixosSystem {
          inherit system;
          modules = commonNixosModules ++ [
            ./hosts/vm.nix
          ];
        };
      };

      apps.${system}.vm = {
        type = "app";
        program = toString (
          pkgs.writeShellScript "run-nixos-vm" ''
            set -euo pipefail
            if [ -z "''${NIX_DISK_IMAGE:-}" ]; then
              tmp_dir=$(mktemp -d)
              trap 'rm -rf -- "$tmp_dir"' EXIT
              export NIX_DISK_IMAGE="$tmp_dir/${vmConfig.networking.hostName}.qcow2"
              ${vmConfig.system.build.vm}/bin/run-${vmConfig.networking.hostName}-vm "$@"
            else
              exec ${vmConfig.system.build.vm}/bin/run-${vmConfig.networking.hostName}-vm "$@"
            fi
          ''
        );
      };
    };
}
