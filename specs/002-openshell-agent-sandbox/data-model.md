# Data Model & Configuration Entities: OpenShell Agent Sandboxing

**Feature**: `002-openshell-agent-sandbox`  
**Date**: 2026-11-24

This is a NixOS / Home Manager / Podman Quadlet / OpenShell infrastructure feature rather than a database-backed application. The entities below represent the declarative configuration artifacts, their ownership boundaries (Constitution Principle II), validation constraints, and lifecycle states.

---

## 1. OpenShell Pin Manifest (`pkgs/openshell/pins.json`)

| Field | Type / Constraint | Purpose |
| ----- | ----------------- | ------- |
| `version` | Semver string (e.g. `"0.1.9"`) | Upstream `ai-openshell/openshell` release tag (without leading `v`) |
| `cli.url` / `cli.sha256` | Release URL + hex SHA-256 | Pinned `openshell-x86_64-unknown-linux-musl.tar.gz` tarball |
| `images.gateway` | `quay.io/ai-openshell/gateway:v<ver>@sha256:...` | Pinned OCI image for Podman Quadlet gateway |
| `images.sandbox` | `quay.io/ai-openshell/sandbox:v<ver>@sha256:...` | Pinned trusted sandbox runtime image in `gateway.toml` |
| `images.supervisor` | `quay.io/ai-openshell/supervisor:v<ver>@sha256:...` | Pinned trusted supervisor image in `gateway.toml` |
| Updater | `scripts/update-openshell` (via `just update` / `just update-openshell`) | Refreshes all pinned fields atomically with a clear Git diff |

---

## 2. OpenShell CLI Package (`pkgs/openshell/default.nix`)

| Attribute | Value / Constraint |
| --------- | ------------------ |
| Source | `pkgs/openshell/pins.json` → `openshell-x86_64-unknown-linux-musl.tar.gz` |
| Prohibited Sources | MUST NOT use `nixpkgs` `openshell`; MUST NOT import upstream `flake.nix` |
| Provided Binaries | `openshell` (statically linked musl binary; zero `autoPatchelfHook` / glibc patching) |
| Owner | Repository flake (`packages.x86_64-linux.openshell`) |

---

## 3. Agent Harness Bundle (`dotfiles/agents/packages.nix` & `dotfiles/agents/home-manager.nix`)

| Attribute | Value / Constraint |
| --------- | ------------------ |
| Members | `pkgs.opencode`, `pkgs.antigravity-cli`, `pkgs.codex`, `pkgs.github-copilot-cli` |
| Included In | `homeConfigurations.portable` (GitHub Codespaces), `packages.x86_64-linux.openshell-agent-image` (OpenShell sandboxes) |
| Excluded From | `nixosConfigurations.t14gen3` (both system and Home Manager layers), `nixosConfigurations.vm` |
| Owner | Single package list module consumed by Codespaces and sandbox image |

---

## 4. OpenShell Host Configuration (`modules/openshell.nix`, imported by `hosts/t14gen3.nix`)

| Attribute | Value / Constraint |
| --------- | ------------------ |
| Target Host | `t14gen3` only (must not require KVM in `vm` or `portable`) |
| Host Groups | `users.users.gorgonzola5000.extraGroups` includes `"kvm"` |
| Kernel Support | KVM Intel virtualization (`kvm-intel` kernel module available on `t14gen3`) |
| Container Runtime | Rootless Podman (`virtualisation.podman.enable = true`, user `podman.socket`) |
| Quadlet Unit | `/etc/containers/systemd/users/openshell-gateway.container` (runs pinned `quay.io/ai-openshell/gateway` image, `UserNS=keep-id`, `Network=host`, mounts `%t/podman/podman.sock:/run/podman/podman.sock`, `/etc/openshell/gateway.toml:/etc/openshell/gateway.toml:ro`, persistent volume `openshell-gateway-state:/var/lib/openshell`, depends on `podman.socket`) |
| Declarative Files | `/etc/openshell/gateway.toml`, `/etc/openshell/policy.yaml` |
| Launcher Binary | `agent-sandbox` (installed on `t14gen3` PATH) |
| Owner | NixOS system layer (no Home Manager overlap) |

---

## 5. Gateway Configuration (`/etc/openshell/gateway.toml`)

| Field | Value | Purpose |
| ----- | ----- | ------- |
| `openshell.version` | `2` | Required by OpenShell v0.1.9 preflight |
| `openshell.gateway.compute_driver` | `"podman"` | Pins rootless Podman driver |
| `openshell.drivers.podman.socket_path` | `"/run/podman/podman.sock"` | Container-side path of mounted rootless Podman socket |
| `openshell.drivers.podman.sandbox_runtime_image` | `pins.images.sandbox` | Digest-pinned trusted sandbox runtime image |
| `openshell.drivers.podman.supervisor_image` | `pins.images.supervisor` | Digest-pinned trusted supervisor image |
| `openshell.drivers.podman.health_check_interval_secs` | `10` | Matches packaged gateway readiness behavior |
| `openshell.drivers.podman.allow_driver_config` | `true` | Permits per-sandbox workspace + `/dev/kvm` mounts |
| `openshell.drivers.podman.enable_bind_mounts` | `true` | Enables host repo and `/dev/kvm` bind mounts |
| `openshell.drivers.podman.resource_admission.enabled` | `false` | Required by OpenShell when bind mounts are enabled |

---

## 6. Sandbox Policy (`/etc/openshell/policy.yaml`)

| Section | Configuration | Validation Rule |
| ------- | ------------- | --------------- |
| `version` | `1` | OpenShell policy schema v1 |
| `filesystem_policy.include_workdir` | `true` | Allows writable `/sandbox` |
| `filesystem_policy.read_only` | System binaries, libraries, `/etc`, `/nix/store` | Denies all unlisted host paths (e.g. `~/.ssh`, `/etc/ssh`) |
| `filesystem_policy.read_write` | `["/sandbox", "/sandbox/workspace", "/tmp", "/nix/var"]` (plus `"/dev/kvm"` in `/etc/openshell/policy-kvm.yaml` when `--kvm` is passed) | Scopes writes to workspace, temp, Nix state; `/dev/kvm` is opt-in only |
| `landlock.compatibility` | `"hard_requirement"` | Fails closed if Landlock cannot be enforced |
| `process.run_as_user` / `run_as_group` | `"sandbox"` / `"sandbox"` (UID/GID 1000) | Non-root; matches host user ownership on bind mounts |
| `network_policies` | Explicit rules for model providers, GitHub, Nix caches | Deny-by-default; no unlisted external destinations |

---

## 7. Sandbox OCI Image (`packages.x86_64-linux.openshell-agent-image`)

| Attribute | Value / Constraint |
| --------- | ------------------ |
| Image Tag | `localhost/nixos-config-openshell-agent:latest` |
| Contents | Agent Harness Bundle + `nix` + `qemu_kvm` + `git` + `gh` + `spec-kit` + `zsh` + `tmux` + `neovim` + `just` + core POSIX/TLS utilities |
| Nix Config (`/etc/nix/nix.conf`) | `experimental-features = nix-command flakes`, `sandbox = false`, `build-users-group =` |
| User / Workdir | `sandbox` (UID/GID 1000), `WORKDIR /sandbox` |
| Lifecycle | Built via `nix build .#openshell-agent-image`, loaded into local Podman store on `t14gen3`, referenced by `agent-sandbox` |

---

## 8. Sandbox Session Lifecycle

```text
[Host: agent-sandbox <repo-dir>]
        │
        ├─ 1. Verify Podman Quadlet openshell-gateway.service & podman.socket are active
        ├─ 2. Ensure localhost/nixos-config-openshell-agent:latest is loaded in Podman
        ├─ 3. Resolve absolute <repo-dir> (default: $PWD)
        ├─ 4. Create/attach OpenShell sandbox via host `openshell` CLI with:
        │       - policy: /etc/openshell/policy.yaml (or /etc/openshell/policy-kvm.yaml with --kvm)
        │       - bind mount: <repo-dir> -> /sandbox/workspace (rw)
        │       - bind mount (only when --kvm): /dev/kvm -> /dev/kvm (rw)
        └─ 5. Interactive shell / agent invocation inside /sandbox/workspace
                └─ On exit/delete: container & temp VM disks cleaned up; repo edits persist in <repo-dir>
```
