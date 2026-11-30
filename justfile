default:
    @just --list

switch:
    git add .
    nixos-rebuild switch --elevate=sudo --flake .

test:
    git add .
    nixos-rebuild dry-run --flake .

vm:
    git add .
    nix run .#vm

agent-vm:
    git add .
    nix run .#agent-vm

update:
    nix flake update
    ./scripts/update-openshell

update-openshell:
    ./scripts/update-openshell

gc:
    sudo nix-collect-garbage -d
    sudo nix-store --optimize
