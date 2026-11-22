# Implementation Plan: Apply personal dotfiles in GitHub Codespaces

**Branch**: `main` (Spec Kit feature: `001-apply-codespaces-dotfiles`) | **Date**: 2026-11-22 | **Spec**: [spec.md](spec.md)

**Input**: [Clarified feature specification](spec.md)

## Summary

Use GitHub's personal dotfiles installer with another project's unchanged devcontainer.
Extract shared terminal preferences from `home.nix` into sources consumed by both Home
Manager and the installer. Use project-provided tools first; supply only missing commands
for the interactive user. [Research](research.md) records the alternatives.

On creation or rebuild, apply the dotfiles revision delivered to setup. `install.sh`
reads the files beside it every time, without identifying or comparing revisions.
Verify that Codespaces delivers updated files on rebuild before claiming support. Neither Git nor `.git`
metadata is an installer dependency. Git remains one of the four user tools: preserve
a PATH-selected copy without looking up its version or package, or provision the locked fallback when absent. Install its configuration
as files; run interactive Git acceptance checks separately, after setup.

After a rebuild, independently verify the **personal dotfiles checkout** against
the current remote default branch. Provide a POSIX shell command `dotfiles-check`
and, where an existing user shell startup include is safe, launch the same check in
the background on the first interactive Codespaces terminal after installation.
The result describes the source checkout; checking the active preferences remains
a separate acceptance step. No check pulls, reapplies settings or edits the project.

For US3, consolidate this repository's existing devcontainer profiles into one
default base-image workspace for local use and GitHub Codespaces. Deliver it on a
separate track from US2: the workspace build and local launch do not depend on
`dotfiles-check` or the two unrelated-project trials. Opted-in smoke tests reuse
the existing installer, extended to supply OpenCode for this repository's workspace.
Keep T013 pending until its own cross-project criteria pass.

## Technical Context

- **Language/version:** Nix with the repository's locked Home Manager and nixpkgs;
  `home.stateVersion = "26.05"` on the workstation. POSIX shell bootstrap; native tool
  configuration for Zsh, tmux, Git, and Neovim.
- **Dependencies:** GitHub Codespaces personal dotfiles, user-writable home, network for
  missing packages. Versioned, digest-checked user-space installer and explicit package
  locks; POSIX shell and Linux utilities including `sha256sum`; no preinstalled Git,
  Nix, sudo, or per-project lifecycle hook required.
- **Storage:** Dotfiles clone, user-owned configuration, private fallback tool prefixes,
  and an ownership manifest. No service or database.
- **Testing:** Compare opted-in and baseline codespaces from the same project revision;
  exercise two distinct projects, missing tools, conflict, offline retry, rebuild and
  opt-out. Include an exported source tree with no `.git` and an image initially
  missing Git; trace setup and retry separately from user-tool checks. Dry-run the
  affected workstation configuration before activation.
- **Target/platform:** Linux Codespaces and the existing `t14gen3` NixOS workstation.
  Configuration alone needs no package lock when the four compatible commands exist.
  V1 provisions missing commands only on x86-64 GNU/Linux with matching locks.
  Report incompatible non-Git settings at setup; check effective Git settings after setup. A user-issued
  codespace rebuild is a delivery trial, not proof that the source was refreshed.
- **Verification dependencies:** After setup only: selected Git, readable personal
  clone metadata, bounded `timeout`, and read access to the clone's remote. Missing
  evidence yields `unknown`; it does not make offline personalization fail.
- **Repository workspace:** One Dev Container JSON referencing a stock base image
  with a non-root user and the installer prerequisites already present. No custom
  Dockerfile, Features, lifecycle commands, host devices, host paths or secret
  injection. Keep tools already on PATH. After opt-in, `install.sh` provisions
  missing profile tools and pinned OpenCode V2 for this repository's workspace.
- **Project type:** Personal configuration repository, two consumers of one portable profile.
- **Performance goals:** Zero manual installation steps per supported project; no package
  download when all commands exist and no reinstall on a same-revision retry.
- **Constraints:** Preserve project command resolution, default shell, credentials and
  working tree. Never import the full workstation profile into a codespace.
- **Scale:** One opted-in account, four tools, one selected dotfiles revision per setup.

## Constitution Check

| Principle | Before research | After design |
|---|---|---|
| Declare persistent configuration | Pass: version preferences and setup instructions. | Shared fragments, package locks, and documented account opt-in reproduce setup. |
| Give each setting one owner | Pass: Home Manager owns the workstation home. | Each environment has one installer; portable values have one source. System modules own no personal destinations. |
| Pin build inputs | Pass: retain `flake.lock`. | No flake update planned. Bootstrap and fallback packages are separately versioned with checksums. |
| Keep secrets out of configuration | Pass: user preferences only. | Explicit portable inventory excludes SSH material, SOPS settings, and machine-specific paths. |
| Validate before switching | Pass: host dry run and runtime checks required. | [Quickstart](quickstart.md) covers the dry run, cross-project behavior and failures. |

Post-design gate: **pass**. The startup include and manual command are versioned,
user-owned installer outputs; no host module, new flake input or stored credential
is required. The workspace definition versions the build and documents local
opt-in; the image owns tools and the installer alone owns user preferences.
Retain `flake.lock`, the existing pinned OpenCode release, and versioned build
inputs; exclude credentials and host devices. US3 changes no host configuration;
the existing workstation dry-run gate still applies to the Home Manager changes.
These are design checks; implementation acceptance trials are pending.

## Project Structure

### Documentation (this feature)

`specs/001-apply-codespaces-dotfiles/` contains this plan, [research](research.md),
the [data model](data-model.md), the [installer contract](contracts/install.md), and
the [freshness CLI contract](contracts/freshness.md), and the
[workspace contract](contracts/devcontainer.md). The [validation guide](quickstart.md)
covers cross-project delivery, freshness verification, and this repository's smoke runs.

### Source Code (repository root)

```text
home.nix                 workstation consumer; keeps host-only settings
dotfiles/portable/       shared tool configuration and editor defaults
install.sh               executable Codespaces entry point
scripts/codespaces/      preflight, package locks, tool provisioning and activation
scripts/codespaces/check-freshness.sh  user-invocable POSIX shell verifier
.devcontainer/devcontainer.json        single default workspace descriptor
README.md                account setup, verification, retry and opt-out instructions
```

**Structure decision:** Keep the installer in the personal repository, beside the
configuration it applies. No changes are required in a consuming project's `.devcontainer/`.
Replace the current default descriptor symlink with a regular file and retire
obsolete Feature lockfiles if no Features remain. Retire superseded profile definitions once
the default builds. Do not require or change the separate `nixos/` VM setup.

## Complexity Tracking

No constitution exceptions.
