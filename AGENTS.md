# AGENTS.md

Guidance for coding agents working in `starfruit6000/nixos-config`.

## Repository Overview

This repository manages:
- **Workstation (`t14gen3`)**: NixOS + Home Manager configuration ([flake.nix](flake.nix), [configuration.nix](configuration.nix), [home.nix](home.nix), [hosts/t14gen3.nix](hosts/t14gen3.nix), [hosts/t14gen3-disko.nix](hosts/t14gen3-disko.nix)).
- **Always-on isolated Ubuntu VM (`modules/dev-vm.nix`)**: Declarative NixOS `systemd` service (`dev-vm.service`) running Ubuntu 26.04 LTS on QEMU + `cloud-init` with loopback SPICE (`127.0.0.1:5930`), zero host filesystem sharing, `AllowAgentForwarding no`, unprivileged `dev-vm` user, and `./install.sh` provisioning for portable dotfiles + AI CLIs (see [README.md](README.md#isolated-ubuntu-vm-modulesdev-vmnix) for SSH/SPICE/reset workflow and manual GitHub PAT + Ruleset setup).
- **Portable dotfiles & AI CLIs (`homeConfigurations.portable`)**: Shared Home Manager modules in [dotfiles/portable/home-manager.nix](dotfiles/portable/home-manager.nix) (`zsh`, `tmux`, `git`, `nvim`, `gh`, `spec-kit`) and [dotfiles/agents/home-manager.nix](dotfiles/agents/home-manager.nix) (`opencode`, `agy`, `codex`, `copilot`).
- **Codespaces & devcontainer bootstrap**: [install.sh](install.sh), `scripts/codespaces/`, [.devcontainer/devcontainer.json](.devcontainer/devcontainer.json), [.github/workflows/pr.yml](.github/workflows/pr.yml), and [.github/workflows/nightly.yml](.github/workflows/nightly.yml).
- **Secrets**: Encrypted with `sops-nix` in [secrets/secrets.enc.yaml](secrets/secrets.enc.yaml) and configured via [.sops.yaml](.sops.yaml).

## Core Principles

All changes must follow the repository constitution in [.specify/memory/constitution.md](.specify/memory/constitution.md):

1. **Declare persistent configuration**: Anything meant to survive a rebuild belongs in the repository. Document any unavoidable manual prerequisite (e.g., GitHub settings or host key setup) in [README.md](README.md).
2. **Give each setting one owner**: System services, hardware, and machine-wide policy belong in NixOS modules; personal dotfiles belong in Home Manager (`home.nix` or `dotfiles/`). Never manage the same target file in both layers.
3. **Pin build inputs**: Keep revisions pinned in [flake.lock](flake.lock). Do not run `nix flake update` or modify `flake.lock` unless the task explicitly asks for an input update, and call out which inputs changed.
4. **Keep secrets out of configuration text**:
   - **Never** commit plaintext passwords, private keys, or API/GitHub tokens.
   - **Never** interpolate secrets into Nix expressions or derivations that enter `/nix/store`. Reference `sops-nix` runtime paths instead.
   - **Do not** modify `secrets/secrets.enc.yaml` or re-encrypt SOPS files in automated PRs—re-encryption requires the maintainer's private `&admin` key.
5. **Validate before switching / merging**: Run relevant evaluation and runtime/script checks before opening a PR, and note what you verified (and what could not be run in your environment).

## Common Commands & Verification

Check [Makefile](Makefile) for host commands (`make test`, `make switch`, `make gc`).

Before opening a PR, run the checks that apply to your changes:

- **Run flake checks** (`t14gen3` and `dev-vm-isolation`):
  ```sh
  nix flake check
  ```
- **Evaluate `t14gen3` NixOS config**:
  ```sh
  nix eval .#nixosConfigurations.t14gen3.config.system.build.toplevel.drvPath
  ```
- **Evaluate portable Home Manager profile**:
  ```sh
  DOTFILES_HOME_USER=test DOTFILES_HOME_PATH=/tmp/test \
    nix eval --impure .#homeConfigurations.portable.activationPackage.drvPath
  ```
- **Dry-run rebuild on `t14gen3`** (when running on the NixOS host):
  ```sh
  make test
  ```
- **Verify portable dotfiles install in a container** (when touching `install.sh`, `dotfiles/`, or `scripts/codespaces/`):
  ```sh
  image=$(jq -r .image .devcontainer/devcontainer.json)
  docker run --rm -u vscode -v "$PWD":/src:ro "$image" /src/scripts/codespaces/verify-install.sh
  ```
- **Verify Ubuntu QEMU VM end-to-end** (when touching `modules/dev-vm.nix`, `install.sh`, or `dotfiles/`, requires `qemu_kvm` + `genisoimage`):
  ```sh
  ./scripts/vm/verify-vm.sh
  ```
- **Check shell scripts** (when editing `install.sh` or `scripts/`): preserve POSIX `sh` compatibility in `install.sh` and `scripts/codespaces/` scripts with `#!/bin/sh`.

## Working Conventions

- **Keep documentation in sync**: Any PR that adds, renames, or removes hosts, VMs, NixOS modules, packages, or `make` targets **must** update both [README.md](README.md) and `AGENTS.md` in the same PR.
- **Minimal, scoped diffs**: Keep changes focused on the assigned issue. Avoid unrelated formatting sweeps or touching unrelated hosts/modules.
- **Do not add `CLAUDE.md`**: Keep agent instructions consolidated in `AGENTS.md` (with [.github/copilot-instructions.md](.github/copilot-instructions.md) pointing here).

## Automated PR Review (GitHub)

Scoped code review rules live in [.github/copilot-instructions.md](.github/copilot-instructions.md) and `.github/instructions/` (`nix.instructions.md`, `vm.instructions.md`, `scripts.instructions.md`), with [.github/PULL_REQUEST_TEMPLATE.md](.github/PULL_REQUEST_TEMPLATE.md) for PR checklists.
