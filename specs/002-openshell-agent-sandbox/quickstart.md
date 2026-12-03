# Quickstart & Validation Guide: OpenShell Agent Sandboxing

**Feature**: `002-openshell-agent-sandbox`  
**Date**: 2026-11-24  
**References**: [spec.md](spec.md), [data-model.md](data-model.md), [contracts/cli-and-config.md](contracts/cli-and-config.md)

---

## Part A: Non-KVM Validation (GitHub Codespaces & Local CI)

These checks do **not** require `/dev/kvm`, Podman, or `t14gen3` host secrets.

### 1. Build & Verify Non-`nixpkgs` OpenShell CLI + Pinned Quadlet Config
```sh
nix build .#openshell
./result/bin/openshell --version
```
Verify `pkgs/openshell/pins.json` pins `version`, `cli.sha256`, and immutable `@sha256:...` digests for `gateway`, `sandbox`, and `supervisor`, and confirm neither `flake.nix` nor `pkgs/openshell/default.nix` references `pkgs.openshell` or `ai-openshell/openshell`'s `flake.nix`.

Verify the generated Quadlet unit, bootstrap service, and gateway TOML on `t14gen3`:
```sh
nix eval --raw .#nixosConfigurations.t14gen3.config.environment.etc.'"containers/systemd/users/openshell-gateway.container"'.text
nix eval --raw .#nixosConfigurations.t14gen3.config.environment.etc.'"openshell/gateway.toml"'.text
nix eval --json .#nixosConfigurations.t14gen3.config.systemd.user.services.openshell-bootstrap.wantedBy
```
**Expected**: `openshell --version` reports `0.1.10`; Quadlet unit references digest-pinned `quay.io/ai-openshell/gateway` with `UserNS=keep-id`, `Network=host`, and `podman.socket` mount; `gateway.toml` pins `compute_driver = "podman"` and digest-pinned `sandbox_runtime_image` and `supervisor_image`; `openshell-bootstrap` is wired to `openshell-gateway.service` and `default.target`.

### 2. Verify Host vs. Codespaces Agent Separation (FR-006, SC-002)
```sh
# Confirm t14gen3 does NOT install any of the four agent harnesses on the host
nix eval --json .#nixosConfigurations.t14gen3.config.environment.systemPackages \
  --apply 'pkgs: map (p: p.pname or p.name or "") pkgs' | grep -E '"(codex|opencode|github-copilot-cli|antigravity-cli)"' && exit 1 || echo "OK: no host system agents"

nix eval --json .#nixosConfigurations.t14gen3.config.home-manager.users.gorgonzola5000.home.packages \
  --apply 'pkgs: map (p: p.pname or p.name or "") pkgs' | grep -E '"(codex|opencode|github-copilot-cli|antigravity-cli)"' && exit 1 || echo "OK: no host home-manager agents"

# Confirm portable (Codespaces) DOES include all four agent harnesses
DOTFILES_HOME_USER=vscode DOTFILES_HOME_PATH=/home/vscode \
  nix eval --impure --json .#homeConfigurations.portable.config.home.packages \
  --apply 'pkgs: map (p: p.pname or p.name or "") pkgs'
```
**Expected**: `t14gen3` has zero occurrences of `codex`, `opencode`, `github-copilot-cli`, or `antigravity-cli`; `homeConfigurations.portable` includes all four alongside `gh` and `spec-kit`; `.devcontainer/devcontainer.json` remains unchanged.

### 3. Verify `just update-openshell` Dry Check & Legacy Cleanup (FR-009, SC-003)
```sh
bash -n scripts/update-openshell
just --list | grep -E 'update|update-openshell'
test ! -e Containerfile
test ! -e scripts/harness
nix eval --json .#nixosConfigurations.t14gen3.config.users.users --apply 'u: builtins.hasAttr "codex" u'
nix eval .#nixosConfigurations.vm.config.system.build.toplevel.drvPath
```
**Expected**: `scripts/update-openshell` passes syntax check; `just update` and `just update-openshell` are listed; `Containerfile` and `scripts/harness` do not exist; `codex` user check returns `false`; `vm` configuration evaluates cleanly.

### 4. NixOS Configuration Dry-Run & Sandbox Image Build (SC-001)
```sh
nix build .#openshell-agent-image .#openshell-agent-kvm-image --dry-run
nix build .#nixosConfigurations.t14gen3.config.system.build.toplevel --dry-run
```
*(On a NixOS host, run `nixos-rebuild dry-run --flake .#t14gen3`.)*

**Expected**: Both dry-runs succeed with zero evaluation errors and zero plaintext secrets in the repository.

---

## Part B: On-ThinkPad (`t14gen3`) Runtime & KVM Validation

> **Scope Note**: Live KVM execution is out of scope for GitHub Codespaces and MUST be executed on `t14gen3` after switching.

### 1. Apply Configuration & Verify Quadlet Services + Templates
```sh
just test
just switch
systemctl --user daemon-reload
systemctl --user enable --now podman.socket openshell-gateway.service openshell-bootstrap.service
systemctl --user status podman.socket openshell-gateway.service openshell-bootstrap.service
openshell status
openshell sandbox template list
```
**Expected**: Podman's Quadlet generator synthesizes `openshell-gateway.service` from `/etc/containers/systemd/users/openshell-gateway.container`; `openshell-bootstrap.service` loads both Nix-built images, registers the local gateway, and reconciles the `agent` and `agent-kvm` templates; `openshell status` reports a healthy local Podman-backed gateway; `openshell sandbox template list` shows both `agent` and `agent-kvm`. Verify `which codex opencode copilot agy` returns not found on the host.

### 2. Configure Provider Credentials (One-Time, Outside Git)
```sh
# Example: register inference provider without writing secrets to repo/Nix store
export OPENROUTER_API_KEY="..."   # or provider-specific key
openshell provider create --name openrouter --type openrouter --from-existing
```
**Expected**: `openshell provider list` shows the configured provider; zero secrets exist in Git or `/nix/store`.

### 3. Launch Default Sandbox Template & Verify Isolation (SC-005)
```sh
cd /path/to/nixos-config
openshell sandbox create --template agent --upload "$PWD:/sandbox" -- bash -c '
  command -v codex opencode copilot agy nix qemu-system-x86_64
  test -w /sandbox && echo "RW workspace OK"
  test ! -e /dev/kvm && echo "KVM absent by default OK"
  ls /home/gorgonzola5000/.ssh 2>/dev/null && echo "FAIL: host ssh readable" || echo "Host isolation OK"
  curl -sf --max-time 5 https://example.com >/dev/null && echo "FAIL: unlisted egress allowed" || echo "Network deny-by-default OK"
'
```
**Expected**: All four agents + `nix` + `qemu-system-x86_64` are found; `/sandbox` is writable; `/dev/kvm` is **not** present by default; host `~/.ssh` is inaccessible; `https://example.com` is denied.

### 4. Execute QEMU/KVM NixOS VM E2E Test Inside Opt-In `agent-kvm` Template (SC-006)
```sh
cd /path/to/nixos-config
openshell sandbox create --template agent-kvm --upload "$PWD:/sandbox" -- bash -c '
  test -r /dev/kvm -a -w /dev/kvm && echo "KVM device accessible"
  cd /sandbox
  qemu-system-x86_64 -enable-kvm -display none -m 256 -nographic -no-reboot -kernel /dev/null 2>&1 | head -n 5 || true
'
```
*(Follow with your repository's NixOS VM e2e test command inside `/sandbox`.)*

**Expected**: `/dev/kvm` is accessible inside the sandbox, QEMU initializes KVM acceleration without falling back to TCG, and the NixOS VM e2e test runs and cleans up temporary disk images on exit.

### 5. Routine Updates
```sh
just update   # updates flake.lock AND pkgs/openshell/pins.json
just test
just switch
systemctl --user restart openshell-bootstrap.service
```
