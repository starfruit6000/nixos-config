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

vm-reset:
    rm -f "${XDG_STATE_HOME:-$HOME/.local/state}/nixos-vm/t14gen3-vm.qcow2"

test-vm:
    git add .
    nix run .#test-vm

agent-vm:
    git add .
    nix run .#agent-vm

update:
    nix flake update
    ./scripts/update-openshell
    ./scripts/update-nemoclaw

update-openshell:
    ./scripts/update-openshell

update-nemoclaw:
    ./scripts/update-nemoclaw

gc:
    sudo nix-collect-garbage -d
    sudo nix-store --optimize
