<!--
Sync Impact Report (remove after review, before commit)
Version change: unversioned scaffold → 1.0.0 (initial adoption)
Modified principles: none previously adopted. Introduced I–V below.
Added sections: Core Principles, Repository Scope, Change Review, Governance.
Removed sections: none.
Deferred items: none.
-->
# nixos-config Constitution

## Core Principles

### I. Declare persistent configuration

A change intended to survive a rebuild MUST be recorded in the repository. If it requires
a manual prerequisite, the change MUST document that step so a fresh installation can
reproduce the result.

### II. Give each setting one owner

System services, hardware settings, and machine-wide policy MUST be declared in NixOS
modules. Personal dotfiles MUST be managed through Home Manager when deployed by the
flake. The same destination file MUST NOT be managed by both layers.

### III. Pin build inputs

Flake input revisions MUST be recorded in `flake.lock`. Changes to locked revisions MUST
identify which inputs were intentionally updated so unrelated upgrades can be spotted.

### IV. Keep secrets out of configuration text

Private keys, passwords, and tokens MUST NOT be committed in plaintext or embedded in
Nix expressions that copy them into the Nix store. System and home modules that need a
repository-managed secret MUST reference its sops-nix runtime path.

### V. Validate before switching

Changes affecting a host MUST pass a rebuild dry run for that host before activation.
When a change affects runtime behavior, its author MUST also identify an observable check,
such as confirming that a changed service starts or that an application loads its dotfile.
A dry run alone cannot verify those outcomes.

## Repository Scope

This repository holds the maintainer's NixOS system configuration and personal dotfiles.
Supporting scripts and development tooling MUST serve the maintenance, validation, or
application of that configuration.

## Change Review

For configuration changes, the maintainer MUST review the affected hosts, the files or
services that will change, and the validation result before switching. For the current
`t14gen3` target, `nixos-rebuild dry-run --flake .#t14gen3` checks the proposed rebuild
without activating it.

## Governance

The maintainer MUST check each change against these principles. If a proposed change
conflicts with a principle, the maintainer MUST revise the change or adopt an amendment
before accepting it.

An amendment MUST state the rule being changed, the reason, and any migration required for
existing configuration. Adoption requires the maintainer's approval and an update to the
version and last-amended date. Increment MAJOR for incompatible removals or redefinitions,
MINOR for new principles or materially expanded guidance, and PATCH for clarifications
that do not change obligations.

**Version**: 1.0.0 | **Ratified**: 2026-11-21 | **Last Amended**: 2026-11-21
