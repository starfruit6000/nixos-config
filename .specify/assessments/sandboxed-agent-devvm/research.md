# Idea Research: Sandboxed Devcontainer/DevVM for Coding Agents

- **Slug**: sandboxed-agent-devvm
- **Created**: 2026-11-23
- **Evidence confidence (overall)**: medium

## Users & Demand

- **Direct user signal (single host owner)**: The repository owner actively uses multiple CLI coding agents (`opencode`, `antigravity-cli`, `codex`, `github-copilot-cli`) and `spec-kit`, all installed via the shared portable Home Manager profile — [source: `dotfiles/portable/home-manager.nix`] (confidence: high, cited).
- **Observed prior investment in agent isolation**: The repository already contains three separate attempts/mechanisms touching agent isolation or containerized/VM workflows (`codex` system user + `scripts/harness`, Podman `Containerfile`, and `.devcontainer/devcontainer.json`), indicating recurring demand for running agents without exposing host credentials — [source: `configuration.nix`, `scripts/harness`, `Containerfile`, `README.md`, `.devcontainer/devcontainer.json`] (confidence: high, cited).
- **High-value host secrets at risk**: The primary workstation (`t14gen3`) stores decrypted SSH private keys (`/home/gorgonzola5000/.ssh/id_ed25519`, `~/.ssh/ansible`), `sops-nix` host-key-backed secrets (`/etc/ssh/ssh_host_ed25519_key`, WireGuard `pbvpn` private key), multiple Kubernetes configs (`~/.kube/animals*`, `~/.kube/meddle*`), cloud CLI tools (`google-cloud-sdk`, `glab`, `gh`), `libsecret`, and personal browser/email profiles (`firefox`, `thunderbird`) — [source: `hosts/t14gen3.nix`, `home.nix`, `configuration.nix`] (confidence: high, cited).
- **Broader developer demand**: Autonomous coding agents execute arbitrary shell commands and package installs based on probabilistic inputs, making indirect prompt injection (via untrusted repos, PRs, READMEs, or agent config files) a widely documented threat vector for secret exfiltration — [source: web search summaries covering NVIDIA, OpenAI, Blaxel, Northflank] (confidence: medium, cited).
- **Frequency and scope of target directories**: It is not yet observed how many distinct project directories the user launches agents in per week, or whether they need concurrent sandboxes — [ASSUMPTION / gap] (confidence: low).

## Prior Art

### Internal (This Repository)

- **Dedicated `codex` system user + `scripts/harness`**: `configuration.nix` defines a `codex` system user (`/var/lib/codex`, `homeMode = "0770"`) while `gorgonzola5000` has `homeMode = "0700"`. `scripts/harness` invokes `sudo -u codex sh -c 'umask 0002; exec codex "$@"'`, and `home.nix` whitelists `/var/lib/codex/repositories/{nixos-config,kodekloud,homelab,resume}` in `git safe.directory` — [source: `configuration.nix`, `home.nix`, `scripts/harness`] (confidence: high, cited).
  - *Why it falls short of the idea*: Requires placing repositories under `/var/lib/codex/repositories/` instead of running from an arbitrary host directory; only wraps `codex`; shares the host kernel, network, `/tmp`, and exposes all repos under `/var/lib/codex/repositories/` to the same `codex` user — [source: `configuration.nix`, `home.nix`, `scripts/harness`] (confidence: high, cited).
- **Podman `agent-sandbox` (`Containerfile` + `README.md`)**: Builds a `debian:trixie-slim` image with `codex` and `copilot` installed via `curl | sh`, run with `podman run --rm -it --userns=keep-id:uid=1000,gid=1000 --volume "$PWD:/workspace:ro" --secret codex-github-pat,type=env,target=CODEX_GITHUB_PAT agent-sandbox` — [source: `Containerfile`, `README.md`] (confidence: high, cited).
  - *Why it falls short of the idea*: Mounts `$PWD` read-only (`:ro`), does not include the user's Nix portable profile (`opencode`, `antigravity-cli`, `nvim`, `tmux`, `zsh`, `spec-kit`) or project-specific Nix toolchains, relies on imperative `curl | sh` installs, and only provides shared-kernel container isolation — [source: `Containerfile`, `README.md`] (confidence: high, cited).
- **NixOS QEMU VM (`hosts/vm.nix` + `apps.x86_64-linux.vm`)**: `nix run .#vm` boots a QEMU VM (`nixos-vm`, 4 GB RAM, 4 cores, ephemeral qcow2 disk, SSH forwarded on port 2222) using `commonNixosModules` without `t14gen3` hardware or `sops` keys — [source: `flake.nix`, `hosts/vm.nix`, `README.md`] (confidence: high, cited).
  - *Why it falls short of the idea*: Boots the full desktop workstation profile (Plasma6, GNOME, Firefox, LibreOffice, TeXLive) and has no mechanism to share an arbitrary host `$PWD` into the guest — [source: `flake.nix`, `configuration.nix`, `home.nix`, `hosts/vm.nix`] (confidence: high, cited).
- **Default Devcontainer + Portable Home Manager Profile (`specs/001-apply-codespaces-dotfiles`)**: `.devcontainer/devcontainer.json` uses a stock `debian:trixie` base image without host secrets or `/dev/kvm`, and `install.sh` activates `homeConfigurations.portable` (`dotfiles/portable/home-manager.nix`), which already separates agent/terminal tools from workstation secrets — [source: `.devcontainer/devcontainer.json`, `install.sh`, `dotfiles/portable/home-manager.nix`, `specs/001-apply-codespaces-dotfiles/spec.md`] (confidence: high, cited).
  - *Relevance*: Demonstrates an existing clean boundary between portable agent/editor tooling and host-only secrets, and `pkgs.devcontainer` and `pkgs.lima` are already installed on the host — [source: `configuration.nix`, `home.nix`] (confidence: high, cited).

### External

- **NixOS `microvm.nix` (KVM hypervisor isolation with `virtiofs`)**: Declarative NixOS microVMs using `qemu`, `crosvm`, or `cloud-hypervisor` with host directory sharing via `virtiofs` and read-only `/nix/store` via EROFS/SquashFS. Used in community agent-sandboxing setups (e.g., `nixbox`, `nanoclaw-sandbox`) for hardware-level kernel separation — [source: web search summaries covering `microvm.nix` docs and GitHub/Reddit community discussions] (confidence: medium, cited).
- **Rootless Podman / OCI agent wrappers**: CLI wrappers (e.g., MaibornWolff's `sandbox` and local container harnesses) that mount `$PWD` into a rootless container per project — [source: web search summaries covering GitHub/Reddit] (confidence: medium, cited).
- **Dev Containers CLI (`devcontainer up`) with rootless Podman**: Standard `devcontainer.json` workflow for reproducible per-repo environments, though community reports emphasize that Dev Containers optimize for reproducibility rather than adversarial isolation — [source: web search summaries covering GitHub/NixOS/Medium] (confidence: medium, cited).
- **Lima (`pkgs.lima`)**: Linux VM manager (already present in `home.nix`) that launches QEMU/VZ VMs with host directory mounts and container runtimes — [source: `home.nix`, web search summary] (confidence: medium, cited).

## Market & Context

- **Current coping mechanisms**: Today the user either runs agents directly on the host (exposing `~/.ssh`, `~/.kube`, `sops` env vars, browser/email data), uses `scripts/harness` (limited to `codex` and repos manually moved into `/var/lib/codex/repositories/`), uses the read-only Podman `Containerfile` (cannot edit `$PWD`, missing Nix/portable tools), or uses GitHub Codespaces (requires pushing code to GitHub and cloud compute) — [source: `home.nix`, `README.md`, `Containerfile`, `scripts/harness`] (confidence: high, cited).
- **Cost of doing nothing**: Running agents on the host carries high blast-radius risk if an agent misbehaves or suffers indirect prompt injection (exfiltrating SSH keys, kubeconfigs, or cloud tokens), while maintaining multiple partial sandboxes (`codex` user, `Containerfile`, `vm`, `.devcontainer`) increases maintenance overhead and friction, encouraging fallback to unsandboxed host execution — [source: `hosts/t14gen3.nix`, `home.nix`, `README.md`; behavioral fallback is ASSUMPTION] (confidence: medium).
- **Industry shift on agent sandboxing**: Security guidance for autonomous coding agents increasingly treats agent execution as untrusted workloads, recommending kernel-level isolation (microVMs/Kata/gVisor), scoped/ephemeral or proxy-injected credentials, and restricted network egress rather than filesystem isolation alone — [source: web search summaries covering NVIDIA, OpenAI, Safeguard, Northflank] (confidence: medium, cited).

## Data & Constraints

- **Host hardware & OS**: Primary host `t14gen3` is `x86_64-linux` NixOS (`stateVersion = "26.05"`, `nixpkgs-unstable`) with Intel KVM (`boot.kernelModules = [ "kvm-intel" ]`) and LUKS-encrypted `btrfs` subvolumes (`/`, `/home`, `/nix`, `/var/log`, `/swap`) — [source: `flake.nix`, `hardware-configuration.nix`, `configuration.nix`] (confidence: high, cited).
- **Already-enabled host virtualization/container tooling**: `virtualisation.podman.enable = true`, `virtualisation.containers.enable = true`, `pkgs.devcontainer`, and `pkgs.lima` are already declared in the host config — [source: `configuration.nix`, `home.nix`] (confidence: high, cited).
- **Unfree agent packages**: `antigravity-cli` and `github-copilot-cli` require `allowUnfreePredicate` in `flake.nix`; `opencode`, `codex`, `gh`, and `spec-kit` are also in `dotfiles/portable/home-manager.nix` — [source: `flake.nix`, `dotfiles/portable/home-manager.nix`] (confidence: high, cited).
- **`virtiofsd` performance and FD limits**: Sharing large workspaces (`.git`, `node_modules`, build trees) over `virtiofs` can hit file-descriptor exhaustion without `inodeFileHandles` tuning and incurs metadata round-trip latency on small-file workloads (e.g., `git status`, large builds) — [source: web search summary of `microvm.nix` GitHub issues/docs] (confidence: medium, cited).
- **Rootless Podman + `devcontainer` CLI friction on NixOS**: Rootless Podman on NixOS requires explicit user-namespace UID mapping (`--userns=keep-id`), non-root `containerUser` (to avoid `/root` permission denied errors), and explicit `DOCKER_HOST=unix:///run/user/$UID/podman/podman.sock` configuration; Docker-in-Docker features often fail rootless — [source: web search summary covering GitHub/NixOS/Medium] (confidence: medium, cited).
- **Filesystem isolation is not complete secret protection**:
  - Any secrets present *inside* the shared directory (e.g., `.env`, unencrypted keys, git remotes with embedded tokens, `secrets/` files) remain readable by the agent — [source: web search summary covering Safeguard/OpenAI] (confidence: high, cited).
  - Credentials passed into the guest for the agent itself (e.g., LLM API keys, OAuth tokens, `CODEX_GITHUB_PAT`) can be read and exfiltrated by any shell command the agent executes if outbound network egress is unrestricted — [source: web search summary covering Safeguard/NVIDIA/OpenAI] (confidence: high, cited).
  - Standard containers (Podman/Docker/Devcontainers) share the host kernel, so a kernel exploit or misconfigured socket/volume mount can break out; microVMs add a hypervisor boundary at the cost of KVM dependency and higher setup complexity — [source: web search summaries covering Northflank/Blaxel/microvm.nix] (confidence: high, cited).

## Evidence Against the Idea

- **False sense of security from filesystem isolation alone**: Mounting only `$PWD` stops an agent from reading `~/.ssh` or `~/.kube`, but does *not* prevent exfiltrating secrets inside `$PWD` (e.g., `.env`), stealing the agent's own API keys/tokens from inside the sandbox, or using unrestricted outbound network access to exfiltrate proprietary source code — [source: web search summaries covering Safeguard, NVIDIA, OpenAI] (confidence: high, cited).
- **Risk of proliferation / maintenance burden**: The repository already has four related mechanisms (`codex` user + `harness`, Podman `Containerfile`, `nix run .#vm`, and `.devcontainer` + `install.sh`). Adding a fifth bespoke devcontainer/devvm without retiring or consolidating existing ones could increase flake/config maintenance burden — [source: `flake.nix`, `Containerfile`, `scripts/harness`, `.devcontainer/devcontainer.json`] (confidence: high, cited).
- **Ergonomic and toolchain friction**: Isolating an agent from the host often breaks workflows that depend on host services (SSH agent forwarding, GPG signing, local Kubernetes clusters, Docker/Podman builds, IDE extensions, or project-specific `nix develop` caches), which can cause users to bypass the sandbox — [ASSUMPTION, corroborated by rootless Podman/devcontainer friction reports] (confidence: medium).
- **Existing tools may already cover 80% of the need**: Updating the existing Podman `Containerfile` (e.g., mounting `:rw` and wrapping in a small script) or using `lima` (already installed in `home.nix`) might satisfy the immediate need without building a custom NixOS devVM system — [source: `Containerfile`, `home.nix`; sufficiency is ASSUMPTION] (confidence: medium).

## Gaps & Open Questions

- [NEEDS CLARIFICATION: Threat model — is the goal primarily defending against accidental/prompt-injected reads of unrelated host files (`~/.ssh`, `~/.kube`, `sops`), or also defending against host kernel exploits (requiring VM/microVM) and network exfiltration of `$PWD` or agent API keys?]
- [NEEDS CLARIFICATION: Should this replace/consolidate any existing mechanisms in this repo (`scripts/harness` + `codex` user, `Containerfile`, `pkgs.lima`, or `apps.vm`), or coexist with them?]
- [NEEDS CLARIFICATION: Which coding agents and project toolchains must work inside the sandbox (e.g., `opencode`, `codex`, `antigravity-cli`, `copilot`, `nix develop`, `bazel`, `kubectl`, `opentofu`), and how does the user want to authenticate those agents (OAuth login persisted in a volume, scoped env var, or host proxy)?]
- [NEEDS CLARIFICATION: Must it work on non-KVM hosts or inside nested containers, or is targeting the `t14gen3` NixOS host (which has `kvm-intel`) sufficient?]
- [NEEDS CLARIFICATION: Does the user want interactive terminal-only access (`zsh`/`tmux`/`nvim`), or also GUI/IDE attachment (e.g., VS Code / Dev Containers client)?]

## Sources

### Local Repository Files (read-only inspection)
- `flake.nix`
- `configuration.nix`
- `home.nix`
- `hosts/t14gen3.nix`
- `hosts/vm.nix`
- `hardware-configuration.nix`
- `dotfiles/portable/home-manager.nix`
- `Containerfile`
- `scripts/harness`
- `.devcontainer/devcontainer.json`
- `install.sh`
- `README.md`
- `specs/001-apply-codespaces-dotfiles/spec.md`

### External Web Search Summaries
*(Obtained via built-in web search summaries; no unrecognized external URLs were directly fetched.)*
- Query: `NixOS microvm.nix OR podman OR devcontainer sandbox AI coding agents filesystem isolation` — summarized sources across `github.com`, `reddit.com`, `medium.com`, `northflank.com`, `agentpatterns.ai` (policy: search-summary-only, no direct fetch)
- Query: `coding agents sandbox security container vs VM prompt injection secret exfiltration .env network` — summarized sources across `openai.com`, `nvidia.com`, `blaxel.ai`, `northflank.com`, `safeguard.sh`, `siddhantkhare.com`, `uniclaw.ai`, `reddit.com`, `youtube.com` (policy: search-summary-only, no direct fetch)
- Query: `microvm.nix virtiofsd host directory share NixOS devvm performance limitations` — summarized sources across `github.com`, `github.io` (policy: search-summary-only, no direct fetch)
- Query: `devcontainer CLI podman rootless NixOS mount current directory workflow limitations` — summarized sources across `github.com`, `nixos.org`, `medium.com`, `asage.dev` (policy: search-summary-only, no direct fetch)
