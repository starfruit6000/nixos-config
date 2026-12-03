---

description: "Actionable, dependency-ordered task list for OpenShell Agent Sandboxing with NixOS VM E2E Support"
---

# Tasks: OpenShell Agent Sandboxing with NixOS VM E2E Support

**Input**: Design documents from `/specs/002-openshell-agent-sandbox/`

**Prerequisites**: `plan.md`, `spec.md`, `research.md`, `data-model.md`, `contracts/cli-and-config.md`, `quickstart.md`

**Tests**: Non-KVM Nix evaluation/build checks run in GitHub Codespaces; live KVM/VM execution verification is explicitly out of scope for Codespaces and documented for execution on `t14gen3`.

**Organization**: Tasks are grouped by user story in priority order to enable independent implementation and validation.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel (different files, no dependencies on incomplete tasks)
- **[Story]**: User story label (`[US1]`–`[US5]`) for traceability
- Exact file paths are included in every task description

---

## Phase 1: Setup (Shared Infrastructure)

**Purpose**: Create the directory layout for OpenShell pins/packaging, decoupled agent harnesses, the NixOS OpenShell Quadlet module, and the update script.

- [X] T001 Create directory structure `pkgs/openshell/`, `dotfiles/agents/`, and `modules/` per `specs/002-openshell-agent-sandbox/plan.md`

---

## Phase 2: Foundational (Blocking Prerequisites)

**Purpose**: Create the centralized OpenShell pin manifest (`pins.json`), the minimal static musl `openshell` CLI derivation (no `nixpkgs` OpenShell, no upstream `flake.nix`), the `just update` integration, and the shared agent harness package list.

**⚠️ CRITICAL**: No user story work can begin until this phase is complete.

- [X] T002 [P] Create `pkgs/openshell/pins.json` pinning `version` (`"0.1.9"`), `cli.url` & `cli.sha256` (`3856ac7b6b2e33d6c8ab72a1036444156516e7303da85a9b13f661a2aa63bd2d` for `openshell-x86_64-unknown-linux-musl.tar.gz`), and immutable `@sha256:...` Quay digests for `images.gateway`, `images.sandbox`, and `images.supervisor`
- [X] T003 [P] Create minimal static musl CLI derivation in `pkgs/openshell/default.nix` reading `pkgs/openshell/pins.json` to install `bin/openshell` (no `autoPatchelfHook`, MUST NOT reference `pkgs.openshell` or upstream `flake.nix`)
- [X] T004 [P] Create shared agent harness bundle definition in `dotfiles/agents/packages.nix` exporting `[ pkgs.opencode pkgs.antigravity-cli pkgs.codex pkgs.github-copilot-cli ]`
- [X] T005 [P] Create `scripts/update-openshell` to query the latest `ai-openshell/openshell` release (or optional tag arg), fetch `openshell-checksums-sha256.txt` for the musl CLI SHA-256, resolve immutable `@sha256:...` digests for `quay.io/ai-openshell/{gateway,sandbox,supervisor}`, and atomically rewrite `pkgs/openshell/pins.json`; wire `update-openshell` into `justfile` (`just update-openshell` and inside `just update` alongside `nix flake update`)
- [X] T006 Wire `packages.x86_64-linux.openshell` into `flake.nix` and verify `nix build .#openshell` produces a working static `openshell` binary reporting `0.1.9`

**Checkpoint**: OpenShell pins, static CLI, `just update` workflow, and the decoupled agent harness bundle are ready.

---

## Phase 3: User Story 1 - Launch a sandboxed coding agent on the NixOS ThinkPad (Priority: P1) 🎯 MVP

**Goal**: Declaratively deploy the OpenShell gateway as a rootless Podman Quadlet, install the static `openshell` CLI, build the 4-agent Nix OCI image, and provide the `agent-sandbox` launcher on `t14gen3`.

**Independent Test**: Build `packages.x86_64-linux.openshell-agent-image` (dry-run) and `nixosConfigurations.t14gen3` (dry-run) in Codespaces; inspect the generated `/etc/containers/systemd/users/openshell-gateway.container` Quadlet unit and `/etc/openshell/gateway.toml` via `nix eval`.

### Implementation for User Story 1

- [X] T007 [P] [US1] Create declarative Nix OCI image derivation in `pkgs/openshell/agent-image.nix` using `pkgs.dockerTools.buildLayeredImage` tagged `localhost/nixos-config-openshell-agent:latest`, non-root user `sandbox` (UID/GID 1000), `WORKDIR /sandbox`, importing `dotfiles/agents/packages.nix` plus `git`, `gh`, `spec-kit`, `zsh`, `tmux`, `neovim`, `just`, `bashInteractive`, `coreutils`, `cacert`, `curl`, `jq`, `openssh`
- [X] T008 [US1] Expose `packages.x86_64-linux.openshell-agent-image` in `flake.nix` (depends on T007)
- [X] T009 [US1] Create NixOS OpenShell module in `modules/openshell.nix` installing `packages.x86_64-linux.openshell`, writing `/etc/openshell/gateway.toml` (`[openshell] version = 2`, `compute_driver = "podman"`, `socket_path = "/run/podman/podman.sock"`, digest-pinned `sandbox_runtime_image` & `supervisor_image` from `pkgs/openshell/pins.json`, `health_check_interval_secs = 10`, `allow_driver_config = true`, `enable_bind_mounts = true`, `[openshell.drivers.podman.resource_admission] enabled = false`), and declaring the rootless Podman Quadlet `/etc/containers/systemd/users/openshell-gateway.container` (`Image=<pinned gateway>`, `UserNS=keep-id`, `Network=host`, `Exec=--bind-address 127.0.0.1 --port 17670`, `Environment=OPENSHELL_DISABLE_TLS=true`, `Environment=OPENSHELL_GRPC_ENDPOINT=http://127.0.0.1:17670`, `Volume=%t/podman/podman.sock:/run/podman/podman.sock`, `Volume=/etc/openshell/gateway.toml:/etc/openshell/gateway.toml:ro`, `Volume=openshell-gateway-state:/var/lib/openshell`, `Environment=OPENSHELL_GATEWAY_CONFIG=/etc/openshell/gateway.toml`, `Environment=OPENSHELL_DB_URL=sqlite:/var/lib/openshell/openshell.db`, `Requires=podman.socket`, `After=podman.socket`)
- [X] T010 [US1] Add `agent-sandbox` launcher wrapper script in `modules/openshell.nix` implementing the CLI contract in `specs/002-openshell-agent-sandbox/contracts/cli-and-config.md` (`--repo`, `--name`, `--policy`, `--kvm`, `--reload-image`, `-h/--help`), automatically ensuring local gateway registration (`openshell gateway add http://127.0.0.1:17670 --local --name local` if absent), rejecting `/` or `$HOME` as `--repo`, omitting `/dev/kvm` by default, ensuring `localhost/nixos-config-openshell-agent:latest` is loaded in Podman, and passing `--driver-config-json` with the scoped read-write `--repo` → `/sandbox/workspace` bind mount (no artificial CPU/memory limits)
- [X] T011 [US1] Import `../modules/openshell.nix` in `hosts/t14gen3.nix` (leaving `hosts/vm.nix` and `configuration.nix` free of `t14gen3`-only OpenShell host config)

**Checkpoint**: User Story 1 delivers a declarative Podman Quadlet gateway, static `openshell` CLI, 4-agent OCI image, and `agent-sandbox` launcher on `t14gen3`.

---

## Phase 4: User Story 2 - Execute NixOS VM E2E tests (QEMU/KVM) from inside a sandboxed agent (Priority: P1)

**Goal**: Enable sandboxed agents on `t14gen3` to build and run QEMU/KVM-accelerated NixOS VM end-to-end tests from inside the OpenShell sandbox without breaking Codespaces evaluation.

**Independent Test**: Verify `modules/openshell.nix` configures KVM group/module access on `t14gen3`, `pkgs/openshell/agent-image.nix` includes `nix` (`sandbox = false`, `experimental-features = nix-command flakes`, `build-users-group =`) and `qemu_kvm`, and `agent-sandbox` omits `/dev/kvm` by default and adds the `/dev/kvm` bind mount + `/etc/openshell/policy-kvm.yaml` only when `--kvm` is passed; verify `nixosConfigurations.t14gen3` and `nixosConfigurations.vm` evaluate cleanly without `/dev/kvm` in Codespaces.

### Implementation for User Story 2

- [X] T012 [P] [US2] Add `nix` and `qemu_kvm` packages plus `/etc/nix/nix.conf` (`experimental-features = nix-command flakes`, `sandbox = false`, `build-users-group =`) and writable `/nix/var` setup to `pkgs/openshell/agent-image.nix`
- [X] T013 [US2] Configure KVM host prerequisites in `modules/openshell.nix`: add `"kvm"` to `users.users.gorgonzola5000.extraGroups` and include `"kvm-intel"` in `boot.kernelModules` for `t14gen3`
- [X] T014 [US2] Update `agent-sandbox` in `modules/openshell.nix` so `/dev/kvm` is omitted by default, and when `--kvm` is passed it validates `/dev/kvm` read/write accessibility (with an actionable error message if absent), selects `/etc/openshell/policy-kvm.yaml` (unless `--policy` was explicitly set), and bind-mounts `/dev/kvm` → `/dev/kvm` (`read_only: false`) via `--driver-config-json`

**Checkpoint**: Sandboxed agents have KVM device passthrough, `qemu_kvm`, and `nix` (`sandbox = false`) configured for NixOS VM e2e tests on `t14gen3`, while Codespaces evaluation remains KVM-free.

---

## Phase 5: User Story 3 - Keep agent harnesses in Codespaces and sandboxes while keeping host dotfiles clean (Priority: P1)

**Goal**: Separate the four coding agent harnesses from `dotfiles/portable/home-manager.nix` so `t14gen3` has zero agent harnesses installed on the host, while `homeConfigurations.portable` (GitHub Codespaces, keeping the bare `.devcontainer/devcontainer.json`) continues to include all four agents.

**Independent Test**: Run `nix eval` against `nixosConfigurations.t14gen3` (both `environment.systemPackages` and `home-manager.users.gorgonzola5000.home.packages`) to verify zero agent harnesses are installed, and against `homeConfigurations.portable` to verify all four (`opencode`, `antigravity-cli`, `codex`, `github-copilot-cli`) plus `gh` and `spec-kit` are present.

### Implementation for User Story 3

- [X] T015 [P] [US3] Create `dotfiles/agents/home-manager.nix` importing `dotfiles/agents/packages.nix` into `home.packages`
- [X] T016 [P] [US3] Remove `pkgs.opencode`, `pkgs.antigravity-cli`, `pkgs.codex`, and `pkgs.github-copilot-cli` from `dotfiles/portable/home-manager.nix` (keeping `pkgs.gh`, `pkgs.spec-kit`, and all shared `zsh`/`tmux`/`git`/`neovim` dotfiles)
- [X] T017 [US3] Import `./dotfiles/agents/home-manager.nix` into `homeConfigurations.portable.modules` in `flake.nix` (do NOT import it in `home.nix` or `commonNixosModules`, and keep `.devcontainer/devcontainer.json` unmodified)

**Checkpoint**: `t14gen3` host has clean dotfiles without agent harnesses; GitHub Codespaces (`homeConfigurations.portable`) and OpenShell sandboxes both include all four agent harnesses and update together via `just update`.

---

## Phase 6: User Story 4 - Enforce predictable workspace, credential, and network boundaries (Priority: P2)

**Goal**: Declaratively define `/etc/openshell/policy.yaml` (default, no `/dev/kvm`) and `/etc/openshell/policy-kvm.yaml` (opt-in `--kvm`, adds `/dev/kvm`) enforcing Landlock hard requirements, non-root `sandbox` identity, read-write access scoped to `/sandbox/workspace`, deny-by-default outbound network allowlist (model providers, GitHub, Nix caches), and zero plaintext secrets.

**Independent Test**: Inspect `/etc/openshell/policy.yaml` and `/etc/openshell/policy-kvm.yaml` against OpenShell policy schema v1 (`version: 1`, `landlock.compatibility: hard_requirement`, non-root `process`, scoped `read_write` with `/dev/kvm` present only in `policy-kvm.yaml`, explicit `network_policies`) and verify zero plaintext secrets in the repository.

### Implementation for User Story 4

- [X] T018 [US4] Add declarative `/etc/openshell/policy.yaml` (default, no `/dev/kvm`) and `/etc/openshell/policy-kvm.yaml` (opt-in `--kvm`, adds `"/dev/kvm"` to `read_write`) in `modules/openshell.nix` using OpenShell policy schema `version: 1`, `filesystem_policy` (`include_workdir: true`, `read_only` system/store paths, `read_write: ["/sandbox", "/sandbox/workspace", "/tmp", "/nix/var"]`), `landlock.compatibility: hard_requirement`, `process: { run_as_user: "sandbox", run_as_group: "sandbox" }`, and deny-by-default `network_policies` allowing only configured model providers (OpenAI, Anthropic, Google/Antigravity, OpenRouter, GitHub Copilot), GitHub (`github.com`, `api.github.com`, `api.githubcopilot.com`, `objects.githubusercontent.com`, `raw.githubusercontent.com`, `codeload.github.com`), and Nix binary caches (`cache.nixos.org`, `channels.nixos.org`, `releases.nixos.org`)
- [X] T019 [US4] Wire `/etc/openshell/policy.yaml` (default) and `/etc/openshell/policy-kvm.yaml` (when `--kvm` is passed) in `agent-sandbox` within `modules/openshell.nix` and confirm zero credentials or tokens are embedded in Nix expressions or repository files

**Checkpoint**: Every OpenShell sandbox session enforces consistent declarative filesystem, Landlock, process, and network egress policies with zero plaintext secrets.

---

## Phase 7: User Story 5 - Replace legacy local sandboxing with OpenShell (Priority: P3)

**Goal**: Remove all legacy local sandboxing artifacts (`Containerfile`, `scripts/harness`, `codex` system user/group, and legacy Podman sandbox docs) so OpenShell is the single authoritative sandboxing mechanism.

**Independent Test**: Verify `Containerfile` and `scripts/harness` are deleted, `codex` user/group and `pkgs.codex` are absent from `configuration.nix`, `harness` and `/var/lib/codex/repositories/*` are removed from `home.nix`, and `nixosConfigurations.t14gen3` + `nixosConfigurations.vm` evaluate cleanly with zero broken references.

### Implementation for User Story 5

- [X] T020 [P] [US5] Remove legacy `Containerfile` and `scripts/harness` (and `.dockerignore` if unused by `.devcontainer`)
- [X] T021 [P] [US5] Remove `users.groups.codex`, `users.users.codex`, `"codex"` from `users.users.gorgonzola5000.extraGroups`, and `codex` from `environment.systemPackages` in `configuration.nix`
- [X] T022 [P] [US5] Remove `(pkgs.writeShellScriptBin "harness" ...)` and legacy `/var/lib/codex/repositories/*` `safe.directory` entries from `home.nix`

**Checkpoint**: Zero legacy Podman/codex/harness sandboxing definitions remain in the repository.

---

## Phase 8: Polish & Cross-Cutting Concerns

**Purpose**: Update repository documentation and run all non-KVM validation checks from `specs/002-openshell-agent-sandbox/quickstart.md`.

- [X] T023 Replace the legacy Podman/harness section in `README.md` with OpenShell Quadlet setup (one-time provider credential setup without plaintext secrets), `just update` / `just update-openshell` instructions, daily `agent-sandbox` usage, running NixOS VM e2e tests inside the sandbox, and the observable on-`t14gen3` post-switch KVM verification checklist
- [X] T024 Run all Part A (Non-KVM) validation checks from `specs/002-openshell-agent-sandbox/quickstart.md` in GitHub Codespaces (`nix build .#openshell`, Quadlet/TOML eval checks, host vs. `portable` agent separation checks, `bash -n scripts/update-openshell`, legacy cleanup checks, `nix build .#openshell-agent-image --dry-run`, `nix build .#nixosConfigurations.t14gen3.config.system.build.toplevel --dry-run`, `nix eval` on `vm`, and plaintext secret scan) and record results

---

## Phase 9: Migrate from `agent-sandbox` Wrapper to Native OpenShell Templates (Option A)

**Purpose**: Replace the custom `agent-sandbox` wrapper script with declarative OpenShell Sandbox Templates (`agent` and `agent-kvm`), image-embedded `/etc/openshell/policy.yaml` via two shared-layer Nix OCI images, and a declarative `openshell-bootstrap.service` user unit.

- [X] T025 Extract shared policy generator into `pkgs/openshell/policy.nix` and parameterize `pkgs/openshell/agent-image.nix` (`includeKvm ? false`) to embed `/etc/openshell/policy.yaml` and tag `localhost/nixos-config-openshell-agent:latest` / `localhost/nixos-config-openshell-agent-kvm:latest`; expose `packages.x86_64-linux.openshell-agent-kvm-image` in `flake.nix`
- [X] T026 Replace `agent-sandbox` in `modules/openshell.nix` with declarative `systemd.user.services.openshell-bootstrap` (loading both images into rootless Podman on store-path changes, registering/selecting the local gateway, and reconciling the `agent` and `agent-kvm` OpenShell templates)
- [X] T027 Update `README.md` and `specs/002-openshell-agent-sandbox/{contracts/cli-and-config.md,plan.md,data-model.md,quickstart.md,research.md}` to reflect the native `agent` / `agent-kvm` templates and `openshell-bootstrap.service`
- [ ] T028 Validate `nixos-rebuild dry-run --flake .#t14gen3`, `nix build .#openshell-agent-image .#openshell-agent-kvm-image --dry-run`, and on-`t14gen3` Part B runtime checks (`openshell-bootstrap.service`, `openshell sandbox template list`, `--template agent`, `--template agent-kvm`)

---

## Dependencies & Execution Order

### Phase Dependencies

- **Phase 1 (Setup)**: No dependencies — starts immediately.
- **Phase 2 (Foundational)**: Depends on Phase 1 — **BLOCKS** all user stories (`T002`–`T005` can run in parallel; `T006` follows `T002`/`T003`).
- **Phase 3 (US1 - P1 MVP)**: Depends on Phase 2 (`T007` → `T008`; `T009` → `T010` → `T011`).
- **Phase 4 (US2 - P1 KVM E2E)**: Depends on Phase 3 (`T012` extends `pkgs/openshell/agent-image.nix`; `T013` and `T014` extend `modules/openshell.nix`).
- **Phase 5 (US3 - P1 Host/Codespaces Separation)**: Depends on Phase 2 (`T004`) — can run in parallel with Phases 3–4 (`T015`, `T016` parallel → `T017`).
- **Phase 6 (US4 - P2 Policy & Security)**: Depends on Phase 3 (`T009`, `T010`).
- **Phase 7 (US5 - P3 Legacy Cleanup)**: Independent of Phases 3–6 (`T020`, `T021`, `T022` all parallel); best validated together with Phase 5.
- **Phase 8 (Polish & Validation)**: Depends on Phases 3–7.

### Parallel Opportunities

- **Foundational**: `T002` (`pkgs/openshell/pins.json`), `T003` (`pkgs/openshell/default.nix`), `T004` (`dotfiles/agents/packages.nix`), and `T005` (`scripts/update-openshell` + `justfile`) can all run in parallel.
- **Across Stories (after Phase 2)**: US3 (`T015`–`T017`) and US5 (`T020`–`T022`) touch completely disjoint files from US1/US2 (`pkgs/openshell/*`, `modules/openshell.nix`, `hosts/t14gen3.nix`) and can run in parallel.
- **Within US5**: `T020`, `T021`, and `T022` touch disjoint files and can all run in parallel.

### Suggested MVP Scope

- **MVP**: Phases 1–3 + Phase 5 (Foundational + US1 + US3) delivers the declarative Podman Quadlet OpenShell gateway, static musl CLI, `just update` pinning workflow, 4-agent OCI image, `agent-sandbox`, and host/Codespaces agent separation.
- **Full Feature**: Adding Phase 4 (US2 KVM/NixOS VM e2e support), Phase 6 (US4 declarative Landlock + network policy), Phase 7 (US5 legacy cleanup), and Phase 8 (docs + Codespaces non-KVM validation) completes all requirements of issue #1.
