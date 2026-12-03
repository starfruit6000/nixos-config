# Implementation Plan: OpenShell Agent Sandboxing with NixOS VM E2E Support

**Branch**: `main` (no dedicated branch; tracked in `.specify/feature.json`) | **Date**: 2026-11-24 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/002-openshell-agent-sandbox/spec.md`

## Summary

Replace all legacy local agent sandboxing (`Containerfile`, `codex` system user/group, `scripts/harness`) with a declarative NVIDIA OpenShell (`ai-openshell/openshell` v0.1.10) setup on the `t14gen3` NixOS ThinkPad. The OpenShell gateway runs as a declarative rootless **Podman Quadlet** (`/etc/containers/systemd/users/openshell-gateway.container`) using upstream's official distroless OCI image `quay.io/ai-openshell/gateway` (pinned by digest alongside `quay.io/ai-openshell/sandbox` and `quay.io/ai-openshell/supervisor`), while only the tiny static musl `openshell` CLI binary is fetched in `pkgs/openshell/default.nix` — without using `nixpkgs` for OpenShell and without importing the upstream OpenShell development flake. All OpenShell versions, SHA-256 checksums, and OCI digests are centralized in `pkgs/openshell/pins.json` and updated via `just update` (`scripts/update-openshell`). The four AI coding agent harnesses (`codex`, `opencode`, `github-copilot-cli`, `antigravity-cli`) are decoupled from `dotfiles/portable/home-manager.nix` so they are **not** installed on the `t14gen3` host, while remaining available in GitHub Codespaces (`homeConfigurations.portable`, keeping the bare `.devcontainer/devcontainer.json`) and inside two declarative Nix-built OpenShell sandbox OCI images (`packages.x86_64-linux.openshell-agent-image` and `packages.x86_64-linux.openshell-agent-kvm-image`) that embed `/etc/openshell/policy.yaml` from a shared `pkgs/openshell/policy.nix`. A declarative user service (`openshell-bootstrap.service`) loads those images into rootless Podman, registers the local gateway, and reconciles two native OpenShell Sandbox Templates (`agent` and `agent-kvm`, where only `agent-kvm` bind-mounts `/dev/kvm` read-write), eliminating any custom `agent-sandbox` wrapper script.

## Technical Context

**Language/Version**: Nix (Flakes, `nixpkgs-unstable`), Bash (bootstrap & update scripts), JSON (`pins.json`), Systemd/Podman Quadlet INI (`.container` & user `.service`), TOML (OpenShell gateway config v2), YAML (OpenShell sandbox policy v1)  
**Primary Dependencies**: `ai-openshell/openshell` v0.1.10 (`quay.io/ai-openshell/{gateway,sandbox,supervisor}` OCI images + static musl `openshell` CLI tarball), Podman 5.x (rootless `podman.socket` + Quadlet generator), QEMU/KVM, Nix (`sandbox = false` inside sandbox), Home Manager, `just`  
**Storage**: Host-mounted `~/.local/state/openshell/openshell.db` SQLite DB + mTLS/JWT state, local Podman OCI image store, ephemeral per-VM qcow2 disk images in `/tmp`  
**Testing**: In GitHub Codespaces (no KVM): `nix build .#openshell`, Quadlet/TOML/systemd unit evaluation checks, `nix eval` package-separation assertions, `bash -n scripts/update-openshell`, `nix build .#openshell-agent-image .#openshell-agent-kvm-image --dry-run`, `nix build .#nixosConfigurations.t14gen3.config.system.build.toplevel --dry-run`, `nix eval` on `vm` and `portable`. On `t14gen3` (post-switch, out of scope for Codespaces): `nixos-rebuild dry-run --flake .#t14gen3`, Quadlet `openshell-gateway.service` & `openshell-bootstrap.service` & `openshell status` & `openshell sandbox template list`, isolation checks (`--template agent`), and live QEMU/KVM NixOS VM e2e test (`--template agent-kvm`).  
**Target Platform**: `x86_64-linux` (`t14gen3` NixOS ThinkPad host; GitHub Codespaces Linux devcontainer for `portable` profile)  
**Project Type**: NixOS system configuration & Home Manager dotfiles flake  
**Performance Goals**: Hardware-accelerated KVM virtualization inside sandboxes (no TCG fallback on `t14gen3`); native `openshell sandbox create --template agent|agent-kvm` launch and single-command updates (`just update`)  
**Constraints**:
- MUST NOT install OpenShell from `nixpkgs`
- MUST NOT use `ai-openshell/openshell`'s `flake.nix`
- MUST run OpenShell gateway as a declarative Podman Quadlet container with pinned image digests
- MUST keep updates easy through `just update` (and `just update-openshell`)
- MUST NOT install the 4 coding agent harnesses on `t14gen3` host
- MUST keep all 4 coding agent harnesses in `homeConfigurations.portable` (Codespaces, bare devcontainer) and inside OpenShell sandboxes
- MUST NOT require `/dev/kvm` during Nix evaluation or dry-run builds in GitHub Codespaces
- `/dev/kvm` MUST be opt-in per sandbox session (`--template agent-kvm`, off by default in `--template agent`); CPU/memory resource limits are not required
- Zero plaintext secrets in Git or `/nix/store`  
**Scale/Scope**: Single maintainer workstation (`t14gen3`), one `vm` test target, one `portable` Codespaces profile

## Constitution Check

*GATE: Checked pre-Phase 0 and re-checked post-Phase 1 design against `nixos-config Constitution v1.0.0`.*

| Principle | Gate Status | Compliance Evidence |
| --------- | ----------- | ------------------- |
| **I. Declare persistent configuration** | PASS | Podman Quadlet (`openshell-gateway.container`), `openshell-bootstrap.service`, `pins.json`, static CLI package, `gateway.toml`, shared `policy.nix` (embedded in OCI images and written to `/etc/openshell/policy*.yaml`), KVM group/module, OCI agent images, native `agent` / `agent-kvm` templates, and `update-openshell` script are all declared in the repository; one-time provider credential setup is documented. |
| **II. Give each setting one owner** | PASS | NixOS (`modules/openshell.nix`) exclusively owns `/etc/containers/systemd/users/openshell-gateway.container`, `openshell-bootstrap.service`, `/etc/openshell/*`, `openshell` CLI, and KVM host settings. Home Manager exclusively owns user dotfiles (`dotfiles/portable/home-manager.nix`). Legacy `codex` user, `Containerfile`, and `scripts/harness` are removed. |
| **III. Pin build inputs** | PASS | OpenShell v0.1.10 CLI SHA-256 and immutable `@sha256:...` Quay image digests (`gateway`, `sandbox`, `supervisor`) are pinned in `pkgs/openshell/pins.json` and updated cleanly via `just update`. All Nix inputs remain pinned in `flake.lock`. |
| **IV. Keep secrets out of configuration text** | PASS | No API keys, PATs, or tokens are committed or placed in `/nix/store`. Credentials are registered at runtime via `openshell provider create` (documented in `README.md` and `quickstart.md`). |
| **V. Validate before switching** | PASS | Dry-run evaluation/build checks run in Codespaces; observable runtime checks (Quadlet + bootstrap service health, template list, isolation, and KVM VM e2e test) are documented in `quickstart.md` and `README.md` for `t14gen3`. |

## Project Structure

### Documentation (this feature)

```text
specs/002-openshell-agent-sandbox/
├── spec.md              # Feature specification (clarified & validated)
├── plan.md              # This file (/speckit-plan output)
├── research.md          # Phase 0 research (Quadlet gateway, static CLI, KVM findings)
├── data-model.md        # Phase 1 configuration entities & ownership
├── quickstart.md        # Phase 1 validation guide (Codespaces vs. t14gen3 KVM)
├── contracts/
│   └── cli-and-config.md # Flake outputs, just update, templates & bootstrap, Quadlet & policy contracts
├── checklists/
│   └── requirements.md  # Spec quality checklist
└── tasks.md             # Phase 2 output (/speckit-tasks)
```

### Source Code (repository root)

```text
pkgs/
└── openshell/
    ├── pins.json                # Single source of truth: OpenShell version, musl CLI SHA-256, pinned Quay digests
    ├── default.nix              # Minimal static musl `openshell` CLI derivation reading pins.json (no nixpkgs openshell, no upstream flake)
    ├── policy.nix               # Shared OpenShell v1 policy YAML generator (default + KVM variant)
    └── agent-image.nix          # Parameterized Nix OCI image (4 agents + nix + qemu_kvm + dev tools + embedded /etc/openshell/policy.yaml)

dotfiles/
├── portable/
│   └── home-manager.nix         # Core portable dotfiles only (zsh, tmux, git, neovim, gh, spec-kit — NO agents)
└── agents/
    ├── packages.nix             # Shared list of 4 agent harnesses (opencode, antigravity-cli, codex, github-copilot-cli)
    └── home-manager.nix         # Home Manager module adding the 4 agents (imported ONLY by portable/Codespaces)

modules/
└── openshell.nix                # NixOS module for t14gen3: KVM access, static openshell CLI,
                                 # Podman Quadlet /etc/containers/systemd/users/openshell-gateway.container (loopback 127.0.0.1:17670),
                                 # openshell-bootstrap.service (Podman image load, gateway registration, `agent` & `agent-kvm` templates),
                                 # /etc/openshell/gateway.toml, /etc/openshell/policy.yaml, and /etc/openshell/policy-kvm.yaml

scripts/
└── update-openshell             # Updates pkgs/openshell/pins.json with latest release tag, CLI SHA-256, and Quay digests

hosts/
└── t14gen3.nix                  # Imports ../modules/openshell.nix

# Modified existing files:
flake.nix                        # Exposes packages.${system}.{openshell,openshell-agent-image,openshell-agent-kvm-image}; adds agents module to homeConfigurations.portable
justfile                         # Adds `update-openshell` recipe and runs it inside `just update`
configuration.nix                # Removes legacy codex user/group, codex from extraGroups, and pkgs.codex
home.nix                         # Removes legacy scripts/harness wrapper and /var/lib/codex safe.directory entries
README.md                        # Replaces legacy Podman/harness section with OpenShell Quadlet + template setup, usage & KVM verification

# Unchanged:
.devcontainer/devcontainer.json  # Kept bare/unmodified per spec 001-apply-codespaces-dotfiles FR-010

# Removed legacy files:
Containerfile                    # Removed (replaced by pkgs/openshell/agent-image.nix + OpenShell)
scripts/harness                  # Removed (replaced by OpenShell templates)
```

**Structure Decision**: Keep host-specific OpenShell Quadlet and KVM configuration isolated in `modules/openshell.nix` (imported only by `hosts/t14gen3.nix`), all OpenShell pins centralized in `pkgs/openshell/pins.json` with `scripts/update-openshell` wired into `just update`, and the decoupled agent harness list under `dotfiles/agents/` so `t14gen3` host, `vm`, `portable` (Codespaces), and OpenShell sandboxes each compose cleanly with single ownership and zero extra CI/GHCR overhead.

## Complexity Tracking

No Constitution violations were identified. No complexity exceptions are required.
