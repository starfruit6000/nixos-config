# Interface Contracts: OpenShell Agent Sandboxing

**Feature**: `002-openshell-agent-sandbox`  
**Date**: 2026-11-24

---

## 1. Flake Outputs Contract (`flake.nix`)

| Output | Type | Contract |
| ------ | ---- | -------- |
| `packages.x86_64-linux.openshell` | Derivation | Builds the static musl `openshell` CLI binary from `pkgs/openshell/pins.json`. Must NOT reference `pkgs.openshell` or upstream `flake.nix`. |
| `packages.x86_64-linux.openshell-agent-image` | Derivation (OCI tarball) | Declarative Nix OCI image containing all 4 agent harnesses (`codex`, `opencode`, `copilot`, `agy`), `nix` (`sandbox = false`), `qemu_kvm`, and developer tooling. |
| `nixosConfigurations.t14gen3` | NixOS System | Includes `modules/openshell.nix`; installs `openshell` CLI + Podman Quadlet `openshell-gateway.container` + `agent-sandbox` + KVM prerequisites; MUST NOT install `codex`, `opencode`, `github-copilot-cli`, or `antigravity-cli` on the host; MUST NOT define `users.users.codex` or `users.groups.codex`. |
| `nixosConfigurations.vm` | NixOS System | Evaluates cleanly without host-only `t14gen3` hardware, secrets, or `codex` user/group. |
| `homeConfigurations.portable` | Home Manager Config | Includes `dotfiles/portable/home-manager.nix` AND `dotfiles/agents/home-manager.nix` (all 4 agent harnesses) for GitHub Codespaces without KVM or OpenShell host dependencies; `.devcontainer/devcontainer.json` stays unmodified bare base image. |

---

## 2. Update Interface Contract (`justfile` & `scripts/update-openshell`)

```text
just update            # Runs `nix flake update` AND `./scripts/update-openshell`
just update-openshell  # Updates only `pkgs/openshell/pins.json` to latest upstream release
```

### Behavioral Guarantees (`scripts/update-openshell`)
- Queries the latest tagged release of `ai-openshell/openshell` (or accepts an explicit tag argument, e.g. `v0.1.9`).
- Fetches `openshell-checksums-sha256.txt` to extract the verified SHA-256 for `openshell-x86_64-unknown-linux-musl.tar.gz`.
- Resolves the immutable `@sha256:...` digests for `quay.io/ai-openshell/gateway:<tag>`, `quay.io/ai-openshell/sandbox:<tag>`, and `quay.io/ai-openshell/supervisor:<tag>`.
- Atomically rewrites `pkgs/openshell/pins.json` (only on full success) so `git diff pkgs/openshell/pins.json` clearly shows every updated pin (Constitution Principle III).

---

## 3. Launcher CLI Contract (`agent-sandbox`)

```text
Usage: agent-sandbox [OPTIONS] [-- COMMAND [ARGS...]]

Options:
  --repo PATH        Host repository directory to mount read-write at /sandbox/workspace
                     (default: current working directory)
  --name NAME        Explicit OpenShell sandbox name (default: repo directory name, max 19 chars)
  --policy PATH      Override policy file (default: /etc/openshell/policy.yaml,
                     or /etc/openshell/policy-kvm.yaml when --kvm is set)
  --kvm              Opt in to bind-mounting /dev/kvm read-write for QEMU/KVM VM e2e tests
                     (disabled by default to minimize kernel attack surface)
  --reload-image     Force reloading the Nix-built OCI image into Podman before launch
  -h, --help         Show usage and exit 0
```

### Behavioral Guarantees
- Rejects mounting `/` or `$HOME` directly as `--repo` to prevent accidental host exposure.
- Does **not** expose `/dev/kvm` by default. When `--kvm` is passed, verifies `/dev/kvm` exists and is readable/writable before launching, printing an actionable error if missing.
- Passes `--driver-config-json` with the scoped read-write bind mount for `--repo` → `/sandbox/workspace`, and adds `/dev/kvm` → `/dev/kvm` only when `--kvm` is passed.
- Does not impose artificial `--cpu` or `--memory` limits.
- Never writes credentials to disk or command history; relies on OpenShell's configured providers (`openshell provider list`).

---

## 4. Quadlet, Gateway & Policy File Contracts

- **Podman Quadlet**: `/etc/containers/systemd/users/openshell-gateway.container`
  - Uses digest-pinned `Image=quay.io/ai-openshell/gateway:...` from `pkgs/openshell/pins.json`.
  - Runs rootless with `UserNS=keep-id`, `Network=host`, bound strictly to loopback `https://127.0.0.1:17670` (`Exec=--bind-address 127.0.0.1 --port 17670`, `Environment=OPENSHELL_GRPC_ENDPOINT=https://127.0.0.1:17670`) with mTLS (`[openshell.gateway.mtls_auth] enabled = true`) and sandbox JWT signing keys auto-bootstrapped on first start into `~/.local/state/openshell/tls` via `ExecStartPre`.
  - Mounts `%t/podman/podman.sock:/run/podman/podman.sock`, `/etc/openshell/gateway.toml:/etc/openshell/gateway.toml:ro`, `%h/.local/state/openshell:%h/.local/state/openshell`, and `%h/.config/openshell:%h/.config/openshell`.
  - Declares `Requires=podman.socket` and `After=podman.socket`.
  - `agent-sandbox` automatically registers `https://127.0.0.1:17670` as the local CLI gateway (`openshell gateway add https://127.0.0.1:17670 --local --name openshell`) if not already configured.
- **Gateway config**: `/etc/openshell/gateway.toml`
  - Declares `[openshell] version = 2`, `compute_driver = "podman"`, `socket_path = "/run/podman/podman.sock"`, and digest-pinned `sandbox_runtime_image` & `supervisor_image` from `pkgs/openshell/pins.json`.
- **Sandbox policies**: `/etc/openshell/policy.yaml` (default, no `/dev/kvm`) and `/etc/openshell/policy-kvm.yaml` (opt-in `--kvm`, adds `/dev/kvm` to `read_write`)
  - Conform to OpenShell policy schema `version: 1` (no unknown keys, no duplicate keys, no `/` in `read_write`).
  - Enforce `landlock.compatibility: hard_requirement`, non-root `process` identity (`sandbox`), read-write `/sandbox/workspace` (plus `/dev/kvm` only in `policy-kvm.yaml`), and explicit network allowlists for model providers, GitHub, and Nix binary caches.
