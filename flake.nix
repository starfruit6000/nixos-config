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
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

#    nur = {
#      url = "github:nix-community/NUR";
#      inputs.nixpkgs.follows = "nixpkgs";
#    };
  };

  outputs =
    inputs@{ self, nixpkgs, home-manager, sops-nix, disko, ... }:
    let
      system = "x86_64-linux";
      allowUnfreePredicate =
        pkg:
        builtins.elem (nixpkgs.lib.getName pkg) [
          "antigravity-cli"
          "github-copilot-cli"
          "google-chrome"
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
      mkAgentVm =
        fenced:
        nixpkgs.lib.nixosSystem {
          inherit system;
          modules = [
            home-manager.nixosModules.home-manager
            ./hosts/agent-vm.nix
            {
              nixpkgs.config = { inherit allowUnfreePredicate; };
              agentVm.fenced = fenced;
              home-manager.useGlobalPkgs = true;
              home-manager.useUserPackages = true;
              home-manager.users.sandbox = {
                imports = [
                  ./dotfiles/portable/home-manager.nix
                  ./dotfiles/agents/home-manager.nix
                ];
                home.stateVersion = "26.05";
                home.file.".gemini/config/mcp_config.json".text = builtins.toJSON {
                  mcpServers = {
                    chrome-devtools = {
                      command = "npx";
                      args = [
                        "-y"
                        "chrome-devtools-mcp@latest"
                        "--browser-url=http://127.0.0.1:9222"
                      ];
                    };
                  };
                };
              };
            }
          ];
        };
      agentVmCli = import ./pkgs/agent-vm {
        inherit pkgs;
        vmPackage = self.nixosConfigurations.agent-vm.config.system.build.vm;
        fencedVmPackage = self.nixosConfigurations.agent-vm-fenced.config.system.build.vm;
      };
    in
    {
      packages.${system} = {
        openshell = pkgs.callPackage ./pkgs/openshell { };
        openshell-agent-image = import ./pkgs/openshell/agent-image.nix {
          inherit pkgs;
          lib = nixpkgs.lib;
        };
        agent-vm = agentVmCli;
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
          specialArgs = { inherit inputs; };
          modules = commonNixosModules ++ [
            ./hosts/t14gen3.nix
            ./hosts/t14gen3-disko.nix
            disko.nixosModules.disko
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

        agent-vm = mkAgentVm false;
        agent-vm-fenced = mkAgentVm true;
      };

      apps.${system} = {
        vm = {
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

        agent-vm = {
          type = "app";
          program = "${agentVmCli}/bin/agent-vm";
        };
      };
    };
}
