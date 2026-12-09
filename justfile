default:
    @just --list

switch:
    git add .
    nixos-rebuild switch --elevate=sudo --flake .

test:
    git add .
    nixos-rebuild dry-run --flake .

update:
    nix flake update

gc:
    sudo nix-collect-garbage -d
    sudo nix-store --optimize
