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
  };

  outputs =
    inputs@{ nixpkgs, home-manager, sops-nix, disko, ... }:
    let
      system = "x86_64-linux";
      allowUnfreePredicate =
        pkg:
        builtins.elem (nixpkgs.lib.getName pkg) [
          "antigravity-cli"
          "github-copilot-cli"
          "ventoy"
        ];
      allowInsecurePredicate =
        pkg:
        builtins.elem (nixpkgs.lib.getName pkg) [
          "ventoy"
        ];
    in
    {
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

      nixosConfigurations.t14gen3 = nixpkgs.lib.nixosSystem {
        inherit system;
        specialArgs = { inherit inputs; };
        modules = [
          ./configuration.nix
          ./hosts/t14gen3.nix
          ./hosts/t14gen3-disko.nix
          disko.nixosModules.disko
          sops-nix.nixosModules.sops
          home-manager.nixosModules.home-manager
          {
            nixpkgs.config = { inherit allowUnfreePredicate allowInsecurePredicate; };
            home-manager.useGlobalPkgs = true;
            home-manager.useUserPackages = true;
            home-manager.extraSpecialArgs = { inherit inputs; };
            home-manager.sharedModules = [ sops-nix.homeManagerModules.sops ];
            home-manager.users.gorgonzola5000 = {
              imports = [ ./home.nix ];
              home.file.".config/mozilla/firefox/profiles.ini".force = true;
            };
          }
        ];
      };
    };
}
