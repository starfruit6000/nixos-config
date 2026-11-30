# nixos-config

## Testing the NixOS configuration in a VM

From the repository root on a NixOS machine, run:

```sh
nix run .#vm
```

(or `just vm`, which stages untracked files before launching).

This builds and boots the portable NixOS configuration (`configuration.nix`,
`home.nix`, and `dotfiles/portable/home-manager.nix`) with `hosts/vm.nix` in
QEMU without requiring `t14gen3` hardware or host-only `sops` keys.

- **Login:** user `gorgonzola5000`, password `test` (passwordless `sudo` in the VM).
- **SSH:** `ssh -p 2222 gorgonzola5000@localhost`
- **Disk:** uses a temporary disk image by default and cleans it up on exit. Set
  `NIX_DISK_IMAGE=./vm.qcow2 nix run .#vm` to keep state across restarts.

## Running AI agents in an OpenShell sandbox (`t14gen3`)

On `t14gen3`, AI coding agent harnesses (`codex`, `opencode`, `copilot`, `agy`) are **not** installed directly on the host OS. Instead, they run inside a declarative [OpenShell](https://github.com/ai-openshell/openshell) sandbox backed by rootless Podman:

- **Gateway**: Declarative rootless Podman Quadlet at `/etc/containers/systemd/users/openshell-gateway.container` running the digest-pinned `quay.io/ai-openshell/gateway` image on loopback (`https://127.0.0.1:17670`) with auto-bootstrapped mTLS + sandbox JWT keys in `~/.local/state/openshell/tls`.
- **CLI**: Static musl `openshell` binary pinned in `pkgs/openshell/pins.json` (neither `nixpkgs` OpenShell nor the upstream OpenShell development flake is used).
- **Sandbox image**: Declaratively built from this flake (`packages.x86_64-linux.openshell-agent-image`) containing `codex`, `opencode`, `copilot`, `agy`, `nix` (`sandbox = false`), and `qemu_kvm`.
- **Policies**: `/etc/openshell/policy.yaml` (default, read-write scoped to `/sandbox`, deny-by-default egress for model providers, GitHub, and Nix binary caches, **no `/dev/kvm`**) and `/etc/openshell/policy-kvm.yaml` (opt-in `--kvm`, adds `/dev/kvm`).

### One-time provider credential setup

Credentials are never stored in Git or `/nix/store`. After `just switch`, register your model provider(s) with OpenShell:

```sh
systemctl --user daemon-reload
systemctl --user enable --now podman.socket openshell-gateway.service
openshell gateway add https://127.0.0.1:17670 --local --name openshell
openshell status

# Example: register an inference provider from an ephemeral shell variable
export OPENROUTER_API_KEY="..."
openshell provider create --name openrouter --type openrouter --from-existing
unset OPENROUTER_API_KEY
```

### Daily usage

From any repository directory on `t14gen3`:

```sh
# Standard coding session (no /dev/kvm exposed)
agent-sandbox

# Run a specific command inside the sandbox
agent-sandbox -- opencode

# Opt in to /dev/kvm for QEMU/KVM NixOS VM end-to-end tests
agent-sandbox --kvm -- bash -c 'cd /sandbox && nix run .#vm'
```

### Updating OpenShell and flake inputs

```sh
just update            # updates flake.lock AND pkgs/openshell/pins.json
just update-openshell  # updates only pkgs/openshell/pins.json
just test
just switch
```

### Post-switch verification checklist (`t14gen3`)

1. Confirm Quadlet gateway is healthy: `systemctl --user status podman.socket openshell-gateway.service && openshell status`.
2. Confirm host has no agent harnesses installed: `which codex opencode copilot agy` returns not found.
3. Confirm default sandbox isolation (no `/dev/kvm`, host `~/.ssh` blocked, unlisted egress blocked):
   ```sh
   agent-sandbox -- bash -c '
     command -v codex opencode copilot agy nix qemu-system-x86_64
     test -w /sandbox
     test ! -e /dev/kvm
     ! ls /home/gorgonzola5000/.ssh 2>/dev/null
     ! curl -sf --max-time 5 https://example.com >/dev/null
   '
   ```
4. Confirm opt-in KVM access and QEMU/KVM VM e2e execution:
   ```sh
   agent-sandbox --kvm -- bash -c 'test -r /dev/kvm -a -w /dev/kvm && echo "KVM OK"'
   ```

## Running AI agents in a QEMU/KVM desktop VM sandbox (`t14gen3`)

Like OpenShell, `modules/agent-vm.nix` keeps AI harnesses (`agy`, `opencode`, `codex`, `copilot`) off the `t14gen3` host and runs them inside an isolated **NixOS QEMU/KVM desktop VM** (`hosts/agent-vm.nix`) with Google Chrome pre-wired to `agy`:

- **Desktop window + native host terminal**: Opens a hardware-accelerated QEMU/KVM GTK window (`-cpu host` + VirGL `virtio-vga-gl`) with XFCE + auto-launched Google Chrome, and automatically attaches an interactive `zsh` shell (or your command) straight into **your `t14gen3` terminal** over a passwordless loopback SSH key.
- **Chrome + `agy` out of the box**: Chrome auto-launches with remote control on `127.0.0.1:9222` and `agy`'s `~/.gemini/config/mcp_config.json` is pre-configured with `chrome-devtools-mcp`. Click around in Chrome inside the VM window and run `agy` right in your host terminal—`agy` sees your open tabs, takes screenshots, inspects the DOM, and checks console/network errors from what you clicked.
- **Scoped workspace**: Mounts only the target repository directory at `/sandbox` (refusing `/` and `$HOME`, matching `agent-sandbox`), while keeping user dotfiles, Chrome profile, and `agy` state in `/home/sandbox`.
- **Optional OpenShell-style network fence**: Pass `--fenced` (or `--policy PATH`) to block all direct internet/LAN access and route VM traffic through a host-side allowlist proxy reading `/etc/agent-vm/policy.yaml` (also compatible with `/etc/openshell/policy.yaml`).

### Usage

After `just switch`, run `agent-vm` from any repository directory on `t14gen3` (or test before switching with `just agent-vm` / `nix run .#agent-vm`):

```sh
# Boot Chrome VM window + drop straight into /sandbox in this terminal
agent-vm

# Boot Chrome VM window + launch agy directly in this terminal
agent-vm -- agy

# Launch with a throwaway disk deleted on exit
agent-vm --ephemeral

# Reset saved disk for this repo (clears Chrome profile / agy login)
agent-vm --reset

# Lock down outbound network to /etc/agent-vm/policy.yaml (hot-reloads on edit)
agent-vm --fenced

# Use an existing OpenShell policy file directly
agent-vm --policy /etc/openshell/policy.yaml

# Open an extra terminal into the running VM
agent-vm connect
```

*(If you close Chrome inside the VM, reopen it with `sandbox-chrome` so `agy` stays connected.)*

## Default devcontainer: local and GitHub Codespaces

The default devcontainer only selects a stock image. It does not install
OpenCode or apply dotfiles at build or startup. No host device or secret is
needed to open the terminal.

- **Locally:** Open this checkout using your Dev Containers client. In the
  container terminal, run `./install.sh` from the repository root and open a new
  terminal. Launch `opencode`.
- **In Codespaces:** Select `starfruit6000/nixos-config` as your personal dotfiles
  repository, then create a fresh Codespace on `starfruit6000/nixos-config`.
  Wait for account-level setup and launch `opencode` in a new terminal. Do not
  run the installer manually for the [smoke test](specs/001-apply-codespaces-dotfiles/quickstart.md#us3-smoke-runs-this-repositorys-default-workspace).
  With dotfiles disabled, the same devcontainer opens a base terminal without
  installing OpenCode or applying this profile.

Home Manager installs OpenCode as part of the same portable profile in this
workspace and in any other Codespace using these dotfiles. Provider
authentication is separate and is not needed to open its interface.

### Use Google AI Pro in a project

The shared Home Manager profile also installs Google's Antigravity CLI. Run
`agy` in your project and follow the sign-in prompts using the Google account
with the AI Pro subscription. Sign in separately in each environment as needed;
credentials are not part of the dotfiles. This does not connect Google AI Pro
to OpenCode or enable Gemini API billing.

## Personal dotfiles in GitHub Codespaces

In [your Codespaces settings](https://github.com/settings/codespaces), enable
**Automatically install dotfiles** and select this repository. Open a new
codespace in your project; no change to its devcontainer is needed.

Setup uses the interactive user's home. `install.sh` just bootstraps Nix if
needed and activates Home Manager. The workstation and Codespaces share
`dotfiles/portable/home-manager.nix` for OpenCode, Antigravity CLI (`agy`),
Codex, GitHub Copilot CLI (`copilot`), GitHub CLI (`gh`), Spec Kit (`specify`),
Zsh, tmux, Git, and Neovim; workstation-only settings are not activated in the
container. The portable profile needs network access for its first build. If Nix
is absent, the standard Linux bootstrap needs permission to initialize `/nix`.

In a new terminal, check `zsh -ic 'alias k; umask'`, Git with
`git config --get init.defaultBranch` outside the project, and Neovim with
`nvim --headless '+lua print(vim.o.clipboard)' +qa`. Inside a tmux session,
`tmux show-options -gv mouse` should print `on`. A repository's local Git
settings take precedence. Check effective values in a fresh terminal.

Home Manager backs up conflicting files to `*.before-home-manager`; inspect
these before migrating settings and resolve any backup collision before retrying. If
downloads were blocked, restore access and retry using the absolute `install.sh`
path in the diagnostic. The Codespaces setup log is normally at
`/workspaces/.codespaces/.persistedshare/creation.log`. Disable automatic
dotfiles installation in account settings to opt out for future codespaces.
