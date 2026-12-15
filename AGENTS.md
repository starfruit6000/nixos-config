# AGENTS.md

Guidance for coding agents working in `starfruit6000/nixos-config`.

## Repository Layout

- [flake.nix](flake.nix) / [flake.lock](flake.lock) — single NixOS target: `nixosConfigurations.t14gen3`.
- [configuration.nix](configuration.nix), [hosts/t14gen3.nix](hosts/t14gen3.nix), [hosts/t14gen3-disko.nix](hosts/t14gen3-disko.nix), [hardware-configuration.nix](hardware-configuration.nix) — NixOS system configuration (including `libvirtd` + `virt-manager` for local VMs).
- [modules/homelab-vms.nix](modules/homelab-vms.nix) — on-demand VM services (`dogs-local`, `echoes-local`) using the `homelab` flake input. The guests use homelab’s own Nixpkgs revision.
- [home.nix](home.nix) — Home Manager configuration and personal dotfiles.
- [secrets/secrets.enc.yaml](secrets/secrets.enc.yaml) & [.sops.yaml](.sops.yaml) — `sops-nix` encrypted secrets.
- [.github/workflows/pr.yml](.github/workflows/pr.yml) — evaluates `nixosConfigurations.t14gen3`.
- [.github/workflows/flake-update.yml](.github/workflows/flake-update.yml) — nightly `nix flake update` PR, runs `pr.yml`, and automerges on success.

## Rules

- Keep README service instructions to a single code block with start and stop commands unless more detail is requested.
- **Never** commit plaintext secrets, embed secrets in `/nix/store`, or modify `secrets/secrets.enc.yaml`.
- **Single owner per setting**: system/hardware/services in NixOS modules, personal dotfiles in Home Manager.
- When adding, changing, or removing flake inputs, commit the corresponding `flake.lock` changes. Keep unrelated inputs at their existing revisions unless a broader update is requested.
- **Do not** add `CLAUDE.md`.
- **Validate before opening a PR**:
  ```sh
  nix eval .#nixosConfigurations.t14gen3.config.system.build.toplevel.drvPath
  ```
