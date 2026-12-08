---
applyTo: "**/*.nix"
---

# Nix & NixOS Review Guidelines

When editing or reviewing `.nix` files, enforce `.specify/memory/constitution.md`:

- **No secrets in `/nix/store`**: Never inline passwords, private keys, API keys, or GitHub tokens in Nix expressions or derivations. Always reference `sops-nix` runtime paths instead.
- **Single owner per setting**: Keep system services, hardware, and machine-wide policy in NixOS modules and personal dotfiles in Home Manager (`home.nix` or `dotfiles/`). Flag duplicate management of the same destination file across both layers.
- **Pinned inputs**: Flag unrequested `flake.lock` changes or unpinned external fetches.
- **Scoped changes**: Do not add new functionality to legacy sandboxes/VMs slated for removal (`modules/openshell.nix`, `modules/nemoclaw.nix`, `pkgs/openshell/`, `pkgs/nemoclaw/`, `pkgs/agent-vm/`, `hosts/*vm*.nix`).
- **Validation**: Confirm Nix evaluation commands (`nix eval` for `t14gen3` and `homeConfigurations.portable`) pass for any Nix change.
