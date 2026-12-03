# Interface Contracts: OpenShell Agent Sandboxing

**Feature**: `002-openshell-agent-sandbox`  
**Date**: 2026-11-24

---

## 1. Flake Outputs Contract (`flake.nix`)

| Output | Type | Contract |
| ------ | ---- | -------- |
| `packages.x86_64-linux.openshell` | Derivation | Builds the static musl `openshell` CLI binary from `pkgs/openshell/pins.json`. Must NOT reference `pkgs.openshell` or upstream `flake.nix`. |
| `packages.x86_64-linux.openshell-agent-image` | Derivation (OCI tarball) | Declarative Nix OCI image (`localhost/nixos-config-openshell-agent:latest`) containing all 4 agent harnesses (`codex`, `opencode`, `copilot`, `agy`), `nix` (`sandbox = false`), `qemu_kvm`, developer tooling, and the default policy embedded at `/etc/openshell/policy.yaml` (no `/dev/kvm`). |
| `packages.x86_64-linux.openshell-agent-kvm-image` | Derivation (OCI tarball) | Declarative Nix OCI image (`localhost/nixos-config-openshell-agent-kvm:latest`) sharing all base layers with `openshell-agent-image` and embedding the KVM policy (`/dev/kvm` added to `read_write`) at `/etc/openshell/policy.yaml`. |
| `nixosConfigurations.t14gen3` | NixOS System | Includes `modules/openshell.nix`; installs `openshell` CLI + Podman Quadlet `openshell-gateway.container` + `openshell-bootstrap.service` (image loading, gateway registration, and `agent` / `agent-kvm` sandbox templates) + KVM prerequisites; MUST NOT install `codex`, `opencode`, `github-copilot-cli`, or `antigravity-cli` on the host; MUST NOT define `users.users.codex` or `users.groups.codex`. |
| `nixosConfigurations.vm` | NixOS System | Evaluates cleanly without host-only `t14gen3` hardware, secrets, or `codex` user/group. |
| `homeConfigurations.portable` | Home Manager Config | Includes `dotfiles/portable/home-manager.nix` AND `dotfiles/agents/home-manager.nix` (all 4 agent harnesses) for GitHub Codespaces without KVM or OpenShell host dependencies; `.devcontainer/devcontainer.json` stays unmodified bare base image. |

---

## 2. Update Interface Contract (`justfile` & `scripts/update-openshell`)

```text
just update            # Runs `nix flake update` AND `./scripts/update-openshell`
just update-openshell  # Updates only `pkgs/openshell/pins.json` to latest upstream release
```

### Behavioral Guarantees (`scripts/update-openshell`)
- Queries the latest tagged release of `ai-openshell/openshell` (or accepts an explicit tag argument, e.g. `v0.1.10`).
- Fetches `openshell-checksums-sha256.txt` to extract the verified SHA-256 for `openshell-x86_64-unknown-linux-musl.tar.gz`.
- Resolves the immutable `@sha256:...` digests for `quay.io/ai-openshell/gateway:<tag>`, `quay.io/ai-openshell/sandbox:<tag>`, and `quay.io/ai-openshell/supervisor:<tag>`.
- Atomically rewrites `pkgs/openshell/pins.json` (only on full success) so `git diff pkgs/openshell/pins.json` clearly shows every updated pin (Constitution Principle III).

---

## 3. Sandbox Templates & Bootstrap Contract (`openshell-bootstrap.service`)

Instead of a custom `agent-sandbox` launcher wrapper, `modules/openshell.nix` declares a systemd user oneshot service (`openshell-bootstrap.service`) that reconciles local Podman images, gateway registration, and two native OpenShell Sandbox Templates:

| Template Name | Image Ref | Embedded Policy (`/etc/openshell/policy.yaml`) | Driver Config |
| ------------- | --------- | ---------------------------------------------- | ------------- |
| `agent` | `localhost/nixos-config-openshell-agent:latest` | Default policy (`read_write: ["/sandbox", "/tmp", "/nix/var"]`, no `/dev/kvm`) | None |
| `agent-kvm` | `localhost/nixos-config-openshell-agent-kvm:latest` | KVM policy (adds `"/dev/kvm"` to `read_write`) | Podman bind mount `/dev/kvm` → `/dev/kvm` (`read_only: false`) |

### Direct CLI Usage

```sh
# Standard coding session (no /dev/kvm exposed)
openshell sandbox create --template agent --upload "$PWD:/sandbox" [-- COMMAND [ARGS...]]

# Opt-in KVM session for QEMU/KVM NixOS VM e2e tests
openshell sandbox create --template agent-kvm --upload "$PWD:/sandbox" [-- COMMAND [ARGS...]]
```

### Behavioral Guarantees
- `openshell-bootstrap.service` runs `After=podman.socket openshell-gateway.service` (`Requires=` and `PartOf=openshell-gateway.service`, `WantedBy=openshell-gateway.service default.target`).
- Loads `openshell-agent-image` and `openshell-agent-kvm-image` into rootless Podman whenever an image is missing or its Nix store derivation path changed (tracked under `~/.local/state/openshell/loaded-agent*-image`).
- Waits for the declaratively configured system gateway (`/etc/openshell/active_gateway` + `/etc/openshell/gateways/openshell/metadata.json` + mTLS symlink) to report ready via `openshell status`.
- Idempotently reconciles the `agent` and `agent-kvm` templates (recreating them only when missing from the gateway or when their declarative image/driver spec changed).
- Does **not** expose `/dev/kvm` in the default `agent` template and does not impose artificial `--cpu` or `--memory` limits.
- Never writes credentials to disk or command history; relies on OpenShell's configured providers (`openshell provider list`).

---

## 4. Quadlet, Gateway & Policy File Contracts

- **Podman Quadlet**: `/etc/containers/systemd/users/openshell-gateway.container`
  - Uses digest-pinned `Image=quay.io/ai-openshell/gateway:...` from `pkgs/openshell/pins.json`.
  - Runs rootless with `UserNS=keep-id`, `Network=host`, bound strictly to loopback `https://127.0.0.1:17670` (`Exec=--bind-address 127.0.0.1 --port 17670`, `Environment=OPENSHELL_GRPC_ENDPOINT=https://127.0.0.1:17670`) with mTLS (`[openshell.gateway.mtls_auth] enabled = true`) and sandbox JWT signing keys auto-bootstrapped on first start into `~/.local/state/openshell/tls` via `ExecStartPre`.
  - Mounts `%t/podman/podman.sock:/run/podman/podman.sock`, `/etc/openshell/gateway.toml:/etc/openshell/gateway.toml:ro`, `%h/.local/state/openshell:%h/.local/state/openshell`, `%h/.local/share/openshell:%h/.local/share/openshell`, and `%h/.config/openshell:%h/.config/openshell`.
  - Declares `Requires=podman.socket` and `After=podman.socket`; `systemd.user.sockets.podman.wantedBy = [ "sockets.target" ]` declaratively enables rootless `podman.socket`.
  - The local gateway is declared system-wide via `/etc/openshell/active_gateway` (`openshell`), `/etc/openshell/gateways/openshell/metadata.json` (`https://127.0.0.1:17670`, `auth_mode: "mtls"`), and a `systemd.tmpfiles.rules` symlink `/etc/openshell/gateways/openshell/mtls` → `~/.config/openshell/gateways/openshell/mtls` (zero imperative `openshell gateway add` required).
- **Gateway config**: `/etc/openshell/gateway.toml`
  - Declares `[openshell] version = 2`, `compute_driver = "podman"`, `socket_path = "/run/podman/podman.sock"`, and digest-pinned `sandbox_runtime_image` & `supervisor_image` from `pkgs/openshell/pins.json`.
- **Sandbox policies**: Shared single source of truth in `pkgs/openshell/policy.nix`, embedded at `/etc/openshell/policy.yaml` inside `openshell-agent-image` (no `/dev/kvm`) and `openshell-agent-kvm-image` (adds `/dev/kvm` to `read_write`), with matching host copies at `/etc/openshell/policy.yaml` and `/etc/openshell/policy-kvm.yaml`.
  - Conform to OpenShell policy schema `version: 1` (no unknown keys, no duplicate keys, no `/` in `read_write`).
  - Enforce `landlock.compatibility: hard_requirement`, non-root `process` identity (`sandbox`), read-write `/sandbox`, `/tmp`, `/nix/var` (plus `/dev/kvm` only in the KVM variant), and explicit network allowlists for model providers, GitHub, and Nix binary caches.
