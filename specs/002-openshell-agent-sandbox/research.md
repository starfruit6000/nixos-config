# Research: OpenShell Agent Sandboxing with NixOS VM E2E Support

**Feature**: `002-openshell-agent-sandbox`  
**Date**: 2026-11-24  
**Upstream Reference**: `ai-openshell/openshell` (formerly `NVIDIA/OpenShell`), latest tagged release `v0.1.9`

---

## 1. OpenShell Deployment: Podman Quadlet Gateway + Static Musl CLI + `just update`

### Decision
Deploy OpenShell without `nixpkgs` and without the upstream `ai-openshell/openshell` development `flake.nix` using a container-first Quadlet architecture pinned in a single metadata file (`pkgs/openshell/pins.json`):
- **Gateway (`openshell-gateway`)**: Run as a declarative rootless **Podman Quadlet** (`/etc/containers/systemd/users/openshell-gateway.container`, owned by `modules/openshell.nix`) using upstream's official distroless OCI image `quay.io/ai-openshell/gateway:<version>@sha256:...`.
- **Trusted runtime & supervisor images**: Pin `quay.io/ai-openshell/sandbox:<version>@sha256:...` and `quay.io/ai-openshell/supervisor:<version>@sha256:...` in `pkgs/openshell/pins.json` and wire them into `/etc/openshell/gateway.toml` (`sandbox_runtime_image`, `supervisor_image`).
- **CLI (`openshell`)**: Package **only** the single statically linked musl CLI binary in `pkgs/openshell/default.nix` from `openshell-x86_64-unknown-linux-musl.tar.gz` (using the version and SHA-256 from `pkgs/openshell/pins.json` — zero `autoPatchelfHook`, zero glibc runtime dependency).
- **Update interface (`just update`)**: Add `scripts/update-openshell` (exposed as `just update-openshell` and invoked by `just update` alongside `nix flake update`) to query the latest `ai-openshell/openshell` GitHub release, fetch the musl CLI SHA-256 from `openshell-checksums-sha256.txt`, resolve the corresponding `quay.io/ai-openshell/{gateway,sandbox,supervisor}` OCI image digests, and rewrite `pkgs/openshell/pins.json`.

### Rationale
- Strictly obeys both hard constraints: does **not** install OpenShell from `nixpkgs` and does **not** import or evaluate `ai-openshell/openshell`'s development `flake.nix`.
- Eliminates glibc binary patching (`autoPatchelfHook`) for `openshell-gateway` by using upstream's official distroless container image via a declarative Podman Quadlet (`docs/how-it-works/gateways/container-deployment.mdx`).
- Because `quay.io/ai-openshell/gateway` is distroless and contains only `openshell-gateway` (verified in `deploy/docker/Dockerfile.gateway`), keeping the tiny static musl `openshell` CLI binary on the host gives clean interactive TTY, SSH/exec forwarding, and `~/.config/openshell` ergonomics without extra container wrappers.
- Centralizing all pinned versions/digests in `pkgs/openshell/pins.json` and updating via `just update` preserves the repository's existing one-command update UX while strictly obeying Constitution Principle III (pinned inputs, explicit Git diff).

### Alternatives Considered
- **Local Nix derivation for both `openshell` and glibc `openshell-gateway`**: Rejected per maintainer preference; requires `autoPatchelfHook` and duplicates upstream's official container deployment path.
- **Podman Quadlet `AutoUpdate=registry` with floating `:latest` tags**: Rejected because floating tags violate Constitution Principle III (pinned inputs).
- **Imperative `install.sh` / `.deb` / `.rpm` / `snap`**: Incompatible with declarative NixOS.
- **`nixpkgs` package or upstream `flake.nix`**: Explicitly prohibited by user requirements.

---

## 2. Compute Driver Selection & QEMU/KVM NixOS VM E2E Execution

### Decision
Use OpenShell's **Podman compute driver** (`compute_driver = "podman"` in `/etc/openshell/gateway.toml`) on `t14gen3`, backed by rootless Podman (`podman.socket`), with:
- Quadlet `openshell-gateway.container` running with `UserNS=keep-id`, `Network=host`, mounting `%t/podman/podman.sock:/run/podman/podman.sock`, `/etc/openshell/gateway.toml:/etc/openshell/gateway.toml:ro`, and a persistent named Podman volume `openshell-gateway-state:/var/lib/openshell`.
- Host `/dev/kvm` bind-mounted read-write into the sandbox workload container via Podman driver config (`--driver-config-json`) **only when explicitly opted in (`--kvm`)** — omitted by default to avoid exposing the host KVM kernel `ioctl` attack surface during everyday coding sessions.
- Host target repository bind-mounted read-write at `/sandbox/workspace`.
- Gateway configuration enabling `allow_driver_config = true`, `enable_bind_mounts = true`, and `[openshell.drivers.podman.resource_admission] enabled = false` (required by upstream `openshell-driver-podman` for host bind mounts).
- Nix inside the sandbox image configured with `sandbox = false`, `experimental-features = nix-command flakes`, and `build-users-group =` so Nix builds work under OpenShell's child seccomp filter.

### Rationale (Verified Against Upstream Source)
- **Why not `openshell-driver-vm` (MicroVM)?** Upstream `crates/openshell-driver-vm/README.md` marks the VM driver as *Experimental* and runs each sandbox inside a `libkrun` microVM without nested KVM passthrough. Running QEMU inside a MicroVM sandbox would lack `/dev/kvm` and fall back to slow software TCG emulation.
- **Why `openshell-driver-podman` works for KVM:**
  - `t14gen3` already enables `virtualisation.podman` and `virtualisation.containers`.
  - Upstream `crates/openshell-core/src/driver_mounts.rs` (`validate_container_mount_target`) only rejects OpenShell's reserved control roots (`/opt/openshell`, `/etc/openshell`, `/run/openshell`, `/.openshell`), so bind-mounting `/dev/kvm` → `/dev/kvm` and `<repo>` → `/sandbox/workspace` is permitted when `enable_bind_mounts = true`.
  - Upstream `crates/openshell-sandbox/src/linux/child_seccomp.rs` blocks namespace creation (`CLONE_NEW*`) and process-signaling abuse, but does **not** block KVM `ioctl` syscalls.
  - Because `CLONE_NEWUSER`/`CLONE_NEWNS` are blocked inside the sandbox, Nix's internal build sandbox must be disabled (`sandbox = false`) inside the sandbox container while OpenShell itself provides the outer filesystem (Landlock), process, and network (supervisor + `network=none`) boundary.
  - On `t14gen3`, adding `gorgonzola5000` to the `kvm` group (and ensuring `kvm-intel` is loaded) grants rootless Podman containers access to `/dev/kvm` when bind-mounted and listed in `filesystem_policy.read_write`.

### Alternatives Considered
- **MicroVM driver (`vm`)**: Rejected because nested KVM is unsupported by `libkrun` microVMs and driver is experimental.
- **Docker driver (`docker`)**: Rejected because `t14gen3` already uses Podman and avoids running a root Docker daemon.
- **CDI device passthrough (`cdi_devices`)**: Checked in `crates/openshell-driver-podman/src/container.rs` — currently restricted by `validate_cdi_gpu_device_request` to GPU devices only, so `/dev/kvm` must use a bind mount.

---

## 3. Sandbox OCI Image Strategy (All Four Agent Harnesses + Nix + QEMU)

### Decision
Build the sandbox OCI image declaratively from this repository's flake (`packages.x86_64-linux.openshell-agent-image`) using `pkgs.dockerTools.buildLayeredImage`. Include:
- The shared agent harness bundle (`codex`, `opencode`, `github-copilot-cli`, `antigravity-cli`).
- NixOS VM e2e test tooling: `nix`, `qemu_kvm`, `git`, `bashInteractive`, `coreutils`, `gnutar`, `gzip`, `findutils`, `gnugrep`, `gnused`, `cacert`, `just`, `openssh`, `curl`, `jq`.
- Non-root user `sandbox` (UID 1000, GID 1000) with `/sandbox` as `WORKDIR` and `/etc/nix/nix.conf` preconfigured (`experimental-features = nix-command flakes`, `sandbox = false`, `build-users-group =`).

### Rationale
- Eliminates imperative `Containerfile` / `curl | sh` agent installation; pins every binary in `flake.lock` (Constitution Principles I & III).
- Guarantees exact parity between the four agent harnesses in GitHub Codespaces and inside OpenShell sandboxes.
- Local image loading (`podman load`) is natively supported by `openshell-driver-podman` without maintaining a separate GHCR CI pipeline.
- Matching UID/GID 1000 (`sandbox`) ensures read-write bind-mounted repository files created inside the sandbox have normal ownership on the host.

---

## 4. Separating Agent Harnesses from Portable Dotfiles (Bare Devcontainer Retained)

### Decision
Keep the bare `.devcontainer/devcontainer.json` (preserving `specs/001-apply-codespaces-dotfiles` FR-010) and split `dotfiles/portable/home-manager.nix` into two clean modules:
1. `dotfiles/portable/home-manager.nix`: Core portable terminal dotfiles & non-agent utilities (`zsh`, `tmux`, `git`, `neovim`, `gh`, `spec-kit`, `EDITOR` env vars). Imported by both `home.nix` (`t14gen3` + `vm`) and `homeConfigurations.portable` (Codespaces).
2. `dotfiles/agents/packages.nix` (and `dotfiles/agents/home-manager.nix`): Defines the four agent harness packages (`opencode`, `antigravity-cli`, `codex`, `github-copilot-cli`). Imported **only** by `homeConfigurations.portable` (Codespaces) and by `packages.x86_64-linux.openshell-agent-image` (OpenShell sandbox image) — **never** by `home.nix`, `configuration.nix`, or `hosts/t14gen3.nix`.

### Rationale
- Directly satisfies FR-006: none of the four agent harnesses are installed on the `t14gen3` host, while GitHub Codespaces (`homeConfigurations.portable`, across *all* repos) and OpenShell sandboxes both receive all four.
- Avoids adding a GitHub Actions / GHCR OCI publishing pipeline and keeps `just update` as the single update mechanism for all four agents.
- Preserves Constitution Principle II (one owner per setting) and `specs/001-apply-codespaces-dotfiles` FR-010.

### Alternatives Considered
- **Prebuilt devcontainer OCI image for `nixos-config` only**: Rejected as heavier to maintain (requires GHCR CI workflow, unfree package handling in CI, digest update automation, only covers `nixos-config` rather than all Codespaces repos, and would require amending `specs/001-apply-codespaces-dotfiles` FR-010).

---

## 5. Policy, Credentials, and Legacy Cleanup

### Decision
- **Ownership**: NixOS module `modules/openshell.nix` (imported by `hosts/t14gen3.nix`) exclusively owns `/etc/containers/systemd/users/openshell-gateway.container`, `systemd.user.services.openshell-bootstrap`, `/etc/openshell/gateway.toml`, `/etc/openshell/policy.yaml`, `/etc/openshell/policy-kvm.yaml`, the `openshell` static CLI package, and KVM host prerequisites. No duplicate Home Manager ownership.
- **Native Templates over Custom Wrapper**: Instead of maintaining a custom `agent-sandbox` CLI wrapper script, `openshell-bootstrap.service` declaratively loads both Nix-built layered OCI images (`openshell-agent-image` and `openshell-agent-kvm-image`) into rootless Podman, registers/selects the local gateway, and reconciles two native OpenShell Sandbox Templates (`agent` and `agent-kvm`). Each image embeds its corresponding policy at `/etc/openshell/policy.yaml` from a shared `pkgs/openshell/policy.nix` helper, so `openshell sandbox create --template agent` and `--template agent-kvm` need neither `--policy` nor `--driver-config-json` on the CLI.
- **Policy (`pkgs/openshell/policy.nix`)**:
  - `version: 1`
  - `filesystem_policy`: `include_workdir: true`, `read_only` for system/Nix store paths, `read_write` for `/sandbox`, `/tmp`, `/nix/var` (plus `/dev/kvm` only in the KVM variant).
  - `landlock`: `compatibility: hard_requirement`.
  - `process`: `run_as_user: "sandbox"`, `run_as_group: "sandbox"`.
  - `network_policies`: deny-by-default; explicit allowlists for GitHub (`github.com`, `api.github.com`, `api.githubcopilot.com`, `objects.githubusercontent.com`, `raw.githubusercontent.com`, `codeload.github.com`), Nix caches (`cache.nixos.org`, `channels.nixos.org`, `releases.nixos.org`), and model provider APIs (OpenAI, Anthropic, Google AI/Antigravity, OpenRouter).
- **Credentials**: Managed via OpenShell providers (`openshell provider create ...`) at runtime on `t14gen3`, never stored in Git or the Nix store (Constitution Principle IV).
- **Legacy Removal**: Remove `Containerfile`, `.dockerignore` (verify unused by `.devcontainer`), `scripts/harness`, `home.nix` `harness` script & `/var/lib/codex/repositories/*` entries, and `configuration.nix` `codex` user/group/package.
