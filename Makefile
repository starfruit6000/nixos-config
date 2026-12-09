.PHONY: help switch test update gc

help:
	@awk 'BEGIN {FS = ":.*##"} /^[a-zA-Z0-9_-]+:.*##/ {printf "  %-12s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

switch: ## Rebuild and switch the current host
	git add .
	nixos-rebuild switch --elevate=sudo --flake .

test: ## Dry-run nixos-rebuild for the current host
	git add .
	nixos-rebuild dry-run --flake .

update: ## Update flake.lock
	nix flake update

gc: ## Garbage-collect and optimize the Nix store
	sudo nix-collect-garbage -d
	sudo nix-store --optimize
