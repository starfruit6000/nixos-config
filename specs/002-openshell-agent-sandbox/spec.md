# Feature Specification: OpenShell Agent Sandboxing with NixOS VM E2E Support

**Feature Branch**: No dedicated branch; specified on `main`.

**Created**: 2026-11-24

**Status**: Draft

**Input**: GitHub issue #1 (`use openshell for sandboxing`) + user requirements: "look at issue #1 on github. i want to run agents sandboxed on my nixos thinkpad. nixpkgs CANNOT be used for openshell installation. flake in the openshell repo is only for openshell development so it CANNOT be used. agents running in these sandboxes must be able to execute e2e tests which launch nixos vms with qemu/kvm. this session is being run in gh codespaces so verification of kvm functionality is not in scope of this task. i want to use speckit to plan out work"

## Clarifications

### Session 2026-11-24

- Q: Which AI coding agents must be runnable inside the OpenShell sandbox? → A: All four agent harnesses (`codex`, `opencode`, `github-copilot-cli` / `copilot`, and `antigravity-cli` / `agy`). Furthermore, these agent harnesses MUST be separated from the shared portable dotfiles so they are **not** installed directly on the `t14gen3` ThinkPad host, while remaining available in GitHub Codespaces and inside OpenShell sandboxes.
- Q: What default isolation posture should the sandbox enforce for the target repository and outbound network access? → A: Read-write access scoped to the launched repository directory, plus deny-by-default outbound network egress allowing only configured model providers, GitHub, and Nix binary caches.
- Q: How should existing legacy sandboxing (`Containerfile`, `codex` system user, `scripts/harness`) be handled? → A: Replace all legacy local sandboxing (`Containerfile`, `codex` system user/group, and `scripts/harness`) with OpenShell.
- Q: Should `/dev/kvm` access be enabled by default or opt-in per sandbox session? → A: Opt-in per sandbox session (off by default to minimize kernel attack surface; explicitly enabled when running QEMU/KVM NixOS VM e2e tests). CPU/memory resource limits are not required.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Launch a sandboxed coding agent on the NixOS ThinkPad (Priority: P1)

As the maintainer of the `t14gen3` NixOS ThinkPad, I want OpenShell installed and configured declaratively on my workstation so that I can start an isolated AI coding agent session (`codex`, `opencode`, `copilot`, or `agy`) against a local repository without installing those agent harnesses directly on my host or giving them unrestricted access to host files, secrets, or system configuration.

**Why this priority**: Providing a working, declaratively configured OpenShell installation and sandboxed agent runtime on `t14gen3` — while keeping agent harnesses off the host OS — is the core requirement of issue #1 and the foundation for all subsequent workflows.

**Independent Test**: Rebuild/dry-run the `t14gen3` NixOS configuration to verify OpenShell and its host prerequisites build cleanly without using `nixpkgs` for OpenShell or the upstream OpenShell development flake, and verify that none of the four agent harnesses (`codex`, `opencode`, `copilot`, `agy`) are installed on the `t14gen3` host. On the ThinkPad, start an OpenShell sandbox for a repository and confirm each of the four agents is available inside the sandbox while host secrets and files outside the allowed workspace remain inaccessible.

**Acceptance Scenarios**:

1. **Given** the `t14gen3` NixOS configuration is built from this repository, **when** OpenShell is installed as part of the system or user configuration, **then** OpenShell is provisioned from a pinned, reproducible non-`nixpkgs` source without relying on the upstream OpenShell development flake.
2. **Given** the maintainer is logged into `t14gen3`, **when** they launch a sandboxed agent session for a repository, **then** the sandbox provides all four coding agents (`codex`, `opencode`, `copilot`, and `agy`) and grants read-write access scoped to the launched repository directory.
3. **Given** the `t14gen3` NixOS configuration is active, **when** checking the host environment outside an OpenShell sandbox, **then** none of the four agent harnesses (`codex`, `opencode`, `copilot`, `agy`) are installed on the ThinkPad host.
4. **Given** an agent is running inside the OpenShell sandbox, **when** it attempts to read host files outside the permitted workspace (such as `/home/gorgonzola5000/.ssh` or `/etc/ssh/ssh_host_ed25519_key`), **then** access is denied by the sandbox boundary.

---

### User Story 2 - Execute NixOS VM E2E tests (QEMU/KVM) from inside a sandboxed agent (Priority: P1)

As the maintainer running an AI coding agent inside an OpenShell sandbox on `t14gen3`, I want the agent to be able to execute end-to-end tests that boot NixOS virtual machines using QEMU/KVM so the agent can validate NixOS configuration or system-level changes autonomously without breaking out of the sandbox.

**Why this priority**: The user explicitly requires sandboxed agents to execute QEMU/KVM-based NixOS VM end-to-end tests; a sandbox that blocks virtualization or Nix VM execution cannot support the maintainer's primary testing workflow.

**Independent Test**: On `t14gen3` (outside the Codespaces session), verify `/dev/kvm` is absent in a default sandbox session, then start an opt-in KVM sandbox and run a NixOS VM end-to-end test (such as launching or testing a NixOS VM with hardware-accelerated QEMU/KVM) from inside the sandbox, confirming the VM boots and the test completes while sandbox filesystem and network policies remain enforced. Within GitHub Codespaces, verify configuration evaluation, build/dry-run, and static policy/host-module checks (live KVM verification is explicitly out of scope in Codespaces).

**Acceptance Scenarios**:

1. **Given** the `t14gen3` host is configured with KVM virtualization support and OpenShell is running, **when** a sandboxed agent is launched with opt-in KVM enabled and invokes a QEMU/KVM NixOS VM end-to-end test, **then** the sandbox provides `/dev/kvm` and Nix tooling so the VM boots with KVM acceleration and the test can run to completion.
2. **Given** a sandboxed agent is launched without opting into KVM, **when** the agent inspects `/dev/kvm`, **then** `/dev/kvm` is not exposed inside the sandbox.
3. **Given** a sandboxed agent runs a NixOS VM end-to-end test, **when** the test finishes or fails, **then** temporary VM disks and processes are cleaned up without leaving stale host state or modifying unauthorized host files.
4. **Given** this repository is validated in GitHub Codespaces without KVM hardware, **when** the maintainer runs the repository's non-KVM validation checks, **then** the configuration evaluates and passes build/dry-run validation, and clear instructions exist for running the observable KVM verification on `t14gen3`.

---

### User Story 3 - Keep agent harnesses in Codespaces and sandboxes while keeping host dotfiles clean (Priority: P1)

As the maintainer, I want the four coding agent harnesses (`codex`, `opencode`, `copilot`, `agy`) separated from my core portable dotfiles so that my `t14gen3` ThinkPad does not have agent harnesses installed directly, while my GitHub Codespaces environment and OpenShell sandboxes both continue to include all four agents alongside my shared terminal preferences.

**Why this priority**: Directly enforces the security boundary on `t14gen3` (agents only run inside sandboxes on the ThinkPad) without regressing the existing GitHub Codespaces workflow from spec `001-apply-codespaces-dotfiles`.

**Independent Test**: Evaluate both `nixosConfigurations.t14gen3` and `homeConfigurations.portable` (used in Codespaces). Confirm `t14gen3` includes the shared terminal dotfiles (`zsh`, `tmux`, `git`, `neovim`, etc.) without any of the four agent harnesses, while `homeConfigurations.portable` includes both the shared terminal dotfiles and all four agent harnesses.

**Acceptance Scenarios**:

1. **Given** the `portable` Home Manager configuration is activated in GitHub Codespaces, **when** the developer opens a terminal, **then** `codex`, `opencode`, `copilot`, and `agy` are all installed and usable alongside the shared terminal dotfiles.
2. **Given** the `t14gen3` NixOS configuration is built, **when** inspecting installed system and Home Manager packages, **then** the shared terminal dotfiles are present and none of `codex`, `opencode`, `copilot`, or `agy` are installed on the host.

---

### User Story 4 - Enforce predictable workspace, credential, and network boundaries (Priority: P2)

As the maintainer, I want OpenShell sandbox policies and credential handling to be declaratively defined in this repository (with no plaintext secrets) so that every sandboxed agent session enforces consistent filesystem, network, and credential boundaries and survives NixOS rebuilds.

**Why this priority**: Declarative, reproducible policy and secret hygiene are required by the repository constitution (Principles I and IV) and are essential for safe autonomous agent execution.

**Independent Test**: Inspect the repository for plaintext secrets (confirming none exist), verify the declarative policy configuration is applied reproducibly across rebuilds, and confirm that an agent inside the sandbox has read-write access only to the launched repository and can reach only allowed endpoints (configured model providers, GitHub, and Nix binary caches) while other outbound destinations are blocked.

**Acceptance Scenarios**:

1. **Given** an agent requires model inference or external API access, **when** the maintainer configures credentials according to the documented workflow, **then** no plaintext secrets are stored in the repository or Nix store, and the agent can make authorized calls without direct access to raw host secret files.
2. **Given** the sandbox policy is active, **when** the agent writes to files inside the launched repository directory, **then** writes succeed; **when** it attempts to write outside the allowed workspace and sandbox scratch areas, **then** access is denied.
3. **Given** the sandbox policy is active, **when** the agent makes outbound network requests to configured model providers, GitHub, or Nix binary caches, **then** requests are permitted; **when** it attempts to reach an unlisted external host, **then** the connection is denied.
4. **Given** the maintainer runs a NixOS rebuild on `t14gen3`, **when** the rebuild completes, **then** OpenShell, its host prerequisites, and its declarative sandbox configuration remain intact without manual re-installation.

---

### User Story 5 - Replace legacy local sandboxing with OpenShell (Priority: P3)

As the maintainer, I want all legacy local sandboxing artifacts (`Containerfile`, the `codex` system user/group, and `scripts/harness`) removed and replaced by OpenShell so that the repository has one clear, authoritative sandboxing workflow with no conflicting configuration or stale documentation.

**Why this priority**: Aligns repository documentation and host configuration with Constitution Principle II (one owner per setting) and removes superseded local sandboxing artifacts.

**Independent Test**: Verify `Containerfile`, `scripts/harness`, and the `codex` system user/group definitions are removed from the repository, confirm `nixosConfigurations.t14gen3` and `nixosConfigurations.vm` still evaluate cleanly, and confirm `README.md` documents only the OpenShell sandboxing workflow.

**Acceptance Scenarios**:

1. **Given** the repository previously contained `Containerfile`, `scripts/harness`, and a `codex` system user/group in `configuration.nix`, **when** OpenShell sandboxing is implemented, **then** those legacy sandboxing definitions and files are removed and `README.md` documents the OpenShell workflow in their place.

---

### Edge Cases

- **No KVM available (e.g., GitHub Codespaces or VM host without nested virtualization)**: Configuration evaluation and NixOS dry-run checks must still succeed, and on-host runtime checks must clearly distinguish KVM-dependent steps from non-KVM checks.
- **Unpinned or drifting OpenShell version**: OpenShell installation must use a pinned version/revision with integrity verification so rebuilds are deterministic and auditable, without pulling from `nixpkgs` or evaluating the upstream OpenShell development flake.
- **Host vs portable profile separation**: Removing agent harnesses from `t14gen3` must not break `homeConfigurations.portable` (used in GitHub Codespaces) or `nixosConfigurations.vm`, and `t14gen3` host-specific OpenShell/KVM configuration must not require KVM hardware during evaluation.
- **Credential absence**: Launching a sandbox or rebuilding the system must succeed even if optional agent/provider credentials have not yet been configured by the user, reporting a clear error only when an agent actually attempts an authenticated call.
- **Concurrent or repeated sandbox sessions**: Running multiple sandboxes or restarting a sandbox after an aborted VM e2e test must not corrupt host state or fail due to leftover locks or temporary disk images.
- **Removing the `codex` system user**: Any remaining references to `codex` (e.g., `extraGroups` in `configuration.nix`, `scripts/harness` in `home.nix`) must be cleaned up so rebuilds do not reference a deleted user/group.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The `t14gen3` NixOS configuration MUST declaratively provision OpenShell and all host prerequisites required to run OpenShell sandboxes for user `gorgonzola5000`.
- **FR-002**: OpenShell MUST NOT be installed from `nixpkgs` and MUST NOT be built or imported using the upstream OpenShell repository's `flake.nix` (which is for OpenShell development only).
- **FR-003**: The OpenShell installation source MUST be pinned (version/revision and integrity hashes/digests) in the repository so rebuilds are reproducible and auditable, and MUST remain easy to update through the repository's `just update` interface.
- **FR-004**: The `t14gen3` host and OpenShell sandbox configuration MUST support opt-in KVM access per sandbox session (disabled by default to minimize kernel attack surface) so agents launched with KVM enabled can execute end-to-end tests that launch NixOS VMs using QEMU/KVM.
- **FR-005**: The OpenShell sandbox MUST provide all four coding agent harnesses (`codex`, `opencode`, `copilot`, and `agy`) ready for interactive or automated execution.
- **FR-006**: The four coding agent harnesses (`codex`, `opencode`, `copilot`, and `agy`) MUST be separated from the shared portable dotfiles module so that they are NOT installed on the `t14gen3` ThinkPad host, while remaining installed in `homeConfigurations.portable` (GitHub Codespaces) and inside OpenShell sandboxes.
- **FR-007**: The sandbox MUST enforce declarative isolation boundaries granting read-write access scoped to the launched repository directory (denying unauthorized host filesystem access) and deny-by-default outbound network egress allowing only configured model providers, GitHub, and Nix binary caches.
- **FR-008**: All credentials and tokens required by sandboxed agents MUST be kept out of repository files and the Nix store; any required one-time setup MUST be documented.
- **FR-009**: All legacy local sandboxing artifacts (`Containerfile`, `scripts/harness`, the `codex` system user/group, and the legacy Podman sandbox section in `README.md`) MUST be removed and replaced by the OpenShell sandboxing configuration and documentation.
- **FR-010**: Changes for OpenShell and KVM support MUST preserve compatibility with `homeConfigurations.portable` (used in GitHub Codespaces) and `nixosConfigurations.vm`, and MUST NOT require KVM hardware during Nix evaluation or dry-run builds.
- **FR-011**: The repository MUST document setup, daily usage for launching a sandboxed agent, running NixOS VM e2e tests inside the sandbox, and the observable post-switch verification checklist for `t14gen3` (including the KVM verification steps that cannot be run in GitHub Codespaces).

### Key Entities

- **OpenShell Host Configuration**: Declarative NixOS system settings on `t14gen3` providing the OpenShell runtime, container/virtualization prerequisites, and KVM access required for sandboxes.
- **Agent Harness Bundle**: The decoupled set of four coding agent harnesses (`codex`, `opencode`, `copilot`, `agy`) included in Codespaces (`portable`) and OpenShell sandboxes, but excluded from the `t14gen3` host OS.
- **Sandbox Policy & Profile**: Declarative specification of what a sandboxed agent may access (read-write repository workspace, virtualization/Nix tooling, deny-by-default network allowlist for model providers, GitHub, and Nix binary caches, and credential mediation).
- **Sandboxed Agent Session**: An isolated execution instance running a coding agent against a repository with the ability to invoke QEMU/KVM NixOS VM end-to-end tests.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: `nixos-rebuild dry-run --flake .#t14gen3` succeeds cleanly in a clean checkout without using `nixpkgs` for OpenShell and without referencing the upstream OpenShell repository flake.
- **SC-002**: `nixosConfigurations.t14gen3` contains zero installations of `codex`, `opencode`, `github-copilot-cli`, or `antigravity-cli` on the host, while `homeConfigurations.portable` continues to include all four agents alongside the shared dotfiles and evaluates cleanly in GitHub Codespaces without KVM hardware.
- **SC-003**: `nixosConfigurations.vm` evaluates cleanly and all legacy sandboxing artifacts (`Containerfile`, `scripts/harness`, `codex` system user/group) are removed with zero broken references.
- **SC-004**: Zero plaintext credentials, API keys, or tokens are committed to the repository or embedded in Nix store derivations.
- **SC-005**: Following the repository documentation alone, the maintainer can launch a default sandboxed agent on `t14gen3` with read-write access to the target repository, verify all four agents are available inside the sandbox, verify `/dev/kvm` is not exposed by default, verify host files outside the allowed workspace are blocked, and verify unlisted outbound network destinations are denied.
- **SC-006**: Following the documented on-ThinkPad verification steps on `t14gen3`, a sandboxed agent launched with opt-in KVM enabled successfully boots a QEMU/KVM NixOS VM end-to-end test and exits cleanly without modifying unauthorized host files. *(Execution of this KVM check is performed on `t14gen3`, outside the GitHub Codespaces session.)*

## Assumptions

- Target workstation is `t14gen3` (`x86_64-linux` ThinkPad running NixOS with Intel virtualization / KVM hardware support) with primary user `gorgonzola5000`.
- OpenShell refers to `ai-openshell/openshell` (formerly `NVIDIA/OpenShell`).
- GitHub Codespaces does not provide `/dev/kvm`; therefore, verification inside this Codespaces session is limited to Nix flake evaluation, package/configuration builds, dry-runs, and static checks, while live KVM/VM execution verification is documented for execution on `t14gen3`.
- Hardware-accelerated KVM inside the sandbox is required for acceptable NixOS VM e2e test performance on `t14gen3`.
- Non-agent CLI tools currently in `dotfiles/portable/home-manager.nix` (`gh`, `spec-kit`) remain part of the shared portable dotfiles (only the four AI coding agent harnesses `codex`, `opencode`, `github-copilot-cli`, and `antigravity-cli` are separated out).
- All persistent configuration must comply with the `nixos-config` Constitution v1.0.0 (declarative config, single owner per setting, pinned inputs, no plaintext secrets, dry-run + observable runtime checks).
