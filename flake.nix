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
          "ventoy"
        ];
      allowInsecurePredicate =
        pkg:
        builtins.elem (nixpkgs.lib.getName pkg) [
          "ventoy"
        ];
      pkgs = import nixpkgs {
        inherit system;
        config = { inherit allowUnfreePredicate allowInsecurePredicate; };
      };
      commonNixosModules = [
        ./configuration.nix
        home-manager.nixosModules.home-manager
        {
          nixpkgs.config = { inherit allowUnfreePredicate allowInsecurePredicate; };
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
      testVmConfig = self.nixosConfigurations.test-vm.config;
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
        nemoclaw = pkgs.callPackage ./pkgs/nemoclaw { };
        openshell = pkgs.callPackage ./pkgs/openshell { };
        openshell-agent-image = import ./pkgs/openshell/agent-image.nix {
          inherit pkgs;
          lib = nixpkgs.lib;
          includeKvm = false;
        };
        openshell-agent-kvm-image = import ./pkgs/openshell/agent-image.nix {
          inherit pkgs;
          lib = nixpkgs.lib;
          includeKvm = true;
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
          specialArgs = { inherit inputs; };
          modules = commonNixosModules ++ [
            ./hosts/vm.nix
            sops-nix.nixosModules.sops
            {
              home-manager.sharedModules = [ sops-nix.homeManagerModules.sops ];
            }
          ];
        };

        test-vm = nixpkgs.lib.nixosSystem {
          inherit system;
          modules = commonNixosModules ++ [
            ./hosts/test-vm.nix
          ];
        };

        agent-vm = mkAgentVm false;
        agent-vm-fenced = mkAgentVm true;
      };

      apps.${system} = {
        vm = {
          type = "app";
          program = toString (
            pkgs.writeShellScript "run-t14gen3-vm" ''
              set -euo pipefail

              state_root="''${XDG_STATE_HOME:-$HOME/.local/state}/nixos-vm"
              default_key="$state_root/ssh_host_ed25519_key"
              key_file="''${VM_SSH_HOST_KEY:-$default_key}"

              if [ ! -f "$key_file" ]; then
                if [ -n "''${VM_SSH_HOST_KEY:-}" ]; then
                  echo "error: VM_SSH_HOST_KEY does not exist: $key_file" >&2
                  exit 1
                fi
                mkdir -p "$state_root"
                chmod 700 "$state_root"
                ${pkgs.openssh}/bin/ssh-keygen -q -t ed25519 -N "" -C "root@t14gen3-vm" -f "$key_file"
                chmod 600 "$key_file"
                chmod 644 "$key_file.pub"
                echo "Generated dedicated VM sops key at: $key_file" >&2
              fi

              if [ ! -r "$key_file" ]; then
                echo "error: VM key is not readable: $key_file" >&2
                exit 1
              fi

              if ! ${pkgs.coreutils}/bin/env -i \
                HOME=/nonexistent \
                SOPS_AGE_SSH_PRIVATE_KEY_FILE="$key_file" \
                ${pkgs.sops}/bin/sops decrypt ${./secrets/secrets.enc.yaml} >/dev/null 2>&1; then
                if [ -r "$key_file.pub" ]; then
                  pub_key="$(cat "$key_file.pub")"
                else
                  pub_key="$(${pkgs.openssh}/bin/ssh-keygen -y -f "$key_file")"
                fi
                cat >&2 <<EOF
              error: VM key ($key_file) cannot decrypt secrets/secrets.enc.yaml yet.

              One-time setup to authorize the VM key without sharing t14gen3's host key:
                1. Ensure .sops.yaml has under keys:
                     - &vm $pub_key
                   and under creation_rules[0].key_groups[0].age:
                     - *vm
                2. Re-encrypt secrets:
                     sops updatekeys secrets/secrets.enc.yaml
                3. Re-run:
                     just vm

              (Or run 'just test-vm' for a clean VM without sops secrets.)
              EOF
                exit 1
              fi

              export QEMU_OPTS="''${QEMU_OPTS:+$QEMU_OPTS }-fw_cfg name=opt/vm/ssh_host_ed25519_key,file=$key_file"

              mkdir -p "$state_root"
              export NIX_DISK_IMAGE="''${NIX_DISK_IMAGE:-$state_root/${vmConfig.networking.hostName}.qcow2}"
              exec ${vmConfig.system.build.vm}/bin/run-${vmConfig.networking.hostName}-vm "$@"
            ''
          );
        };

        test-vm = {
          type = "app";
          program = toString (
            pkgs.writeShellScript "run-nixos-test-vm" ''
              set -euo pipefail
              if [ -z "''${NIX_DISK_IMAGE:-}" ]; then
                tmp_dir=$(mktemp -d)
                trap 'rm -rf -- "$tmp_dir"' EXIT
                export NIX_DISK_IMAGE="$tmp_dir/${testVmConfig.networking.hostName}.qcow2"
                ${testVmConfig.system.build.vm}/bin/run-${testVmConfig.networking.hostName}-vm "$@"
              else
                exec ${testVmConfig.system.build.vm}/bin/run-${testVmConfig.networking.hostName}-vm "$@"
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
