# nixos-config

Declarative NixOS + Home Manager configuration for `t14gen3` (ThinkPad), local test VMs, and GitHub Codespaces dotfiles.

## Commands (`just`)

| Command | Purpose |
| :--- | :--- |
| `just test` | Dry-run `nixos-rebuild` for the current host |
| `just switch` | Rebuild and switch the current host |
| `just update` | Update `flake.lock` and `pkgs/openshell/pins.json` |
| `just update-openshell` | Update only `pkgs/openshell/pins.json` |
| `just vm` | Boot persistent `t14gen3`-equivalent VM (OpenShell, `agent-vm`, nested KVM, `sops`) |
| `just vm-reset` | Delete the saved `just vm` disk image |
| `just test-vm` | Boot ephemeral portable VM (no `t14gen3` modules or `sops` secrets) |
| `just agent-vm` | Run the Chrome + `agy` desktop sandbox VM from this checkout |
| `just gc` | Garbage-collect and optimize the Nix store |

## Fresh install / reinstall (`t14gen3`)

Disk layout, LUKS, and Btrfs subvolumes are managed by [hosts/t14gen3-disko.nix](hosts/t14gen3-disko.nix).

1. Boot the NixOS live ISO, connect to the network, and clone this repo:
   ```sh
   git clone https://github.com/starfruit6000/nixos-config.git && cd nixos-config
   ```
2. Partition, encrypt, format, and mount at `/mnt` with `disko`:
   ```sh
   sudo nix --experimental-features "nix-command flakes" run github:nix-community/disko -- \
     --mode destroy,format,mount ./hosts/t14gen3-disko.nix
   ```
3. Generate `hardware-configuration.nix` without filesystems (so `disko` stays the sole owner of mounts and LUKS):
   ```sh
   sudo nixos-generate-config --root /mnt --no-filesystems --show-hardware-config > hardware-configuration.nix
   ```
4. Generate the new host SSH key under `/mnt` and authorize it in `.sops.yaml` so `sops-nix` can decrypt secrets on first boot:
   ```sh
   sudo install -d -m 0755 /mnt/etc/ssh
   sudo ssh-keygen -t ed25519 -N "" -C "root@t14gen3" -f /mnt/etc/ssh/ssh_host_ed25519_key
   cat /mnt/etc/ssh/ssh_host_ed25519_key.pub
   ```
   Replace `&root` in `.sops.yaml` with that public key, then re-encrypt `secrets/secrets.enc.yaml` using your `&admin` key:
   ```sh
   SOPS_AGE_SSH_PRIVATE_KEY_FILE=/path/to/admin-key \
     nix --experimental-features "nix-command flakes" run nixpkgs#sops -- updatekeys secrets/secrets.enc.yaml
   ```
5. Install NixOS and reboot:
   ```sh
   git add hardware-configuration.nix .sops.yaml secrets/secrets.enc.yaml
   sudo nixos-install --flake .#t14gen3
   sudo reboot
   ```

## VMs

- `just vm` (`t14gen3-vm`): Mirrors `t14gen3` software, services, nested KVM (`-cpu host`), and `sops-nix` secrets.
  - Disk: persistent at `~/.local/state/nixos-vm/t14gen3-vm.qcow2` (`NIX_DISK_IMAGE=...` to override, `just vm-reset` to wipe).
  - SSH / Login: `ssh -p 2222 gorgonzola5000@127.0.0.1` (authorized via `id_ed25519.pub` or password `test`, passwordless `sudo`).
  - Secrets key: uses a dedicated user-owned key at `~/.local/state/nixos-vm/ssh_host_ed25519_key` (`VM_SSH_HOST_KEY=...` to override). On first run, `just vm` generates the key and prints the `.sops.yaml` + `sops updatekeys` step if it cannot decrypt `secrets/secrets.enc.yaml` yet.
- `just test-vm` (`nixos-vm`): Ephemeral portable VM (`configuration.nix` + `home.nix` only; no host keys or nested KVM required). Same login and SSH port `2222`.

## AI agent sandboxes (`t14gen3`)

AI harnesses (`codex`, `opencode`, `copilot`, `agy`) are excluded from the `t14gen3` host OS and run inside sandboxes instead.

### OpenShell (Podman + templates)

`modules/openshell.nix` declaratively configures the rootless Podman Quadlet gateway (`https://127.0.0.1:17670`), system-wide gateway metadata (`/etc/openshell/`), and `openshell-bootstrap.service`, which loads both Nix-built images and reconciles two templates (`agent` and `agent-kvm`, each with its policy embedded at `/etc/openshell/policy.yaml`).

Daily usage (run from a repository directory, not `/` or `$HOME`):
```sh
# Standard session (no /dev/kvm; moves to Completed on exit unless --no-keep is passed)
openshell sandbox create --template agent --upload "$PWD:/sandbox" -- opencode

# Throwaway session deleted automatically when you exit
openshell sandbox create --template agent --no-keep --upload "$PWD:/sandbox"

# Opt-in KVM session for NixOS VM e2e tests
openshell sandbox create --template agent-kvm --upload "$PWD:/sandbox" -- bash -c 'cd /sandbox && nix run .#test-vm'

# Manage sandboxes
openshell sandbox list
openshell sandbox connect <name>
openshell sandbox stop <name>
openshell sandbox start <name>
openshell sandbox delete <name>
```

Verify after `just switch` (run `systemctl --user restart openshell-bootstrap.service` if images updated):
```sh
openshell status && openshell sandbox template list
openshell sandbox create --template agent --upload "$PWD:/sandbox" -- bash -c 'command -v codex opencode copilot agy nix qemu-system-x86_64 && test ! -e /dev/kvm && ! curl -sf --max-time 5 https://example.com >/dev/null'
openshell sandbox create --template agent-kvm --upload "$PWD:/sandbox" -- bash -c 'test -r /dev/kvm -a -w /dev/kvm && echo "KVM OK"'
```

### `agent-vm` (isolated desktop VM with Chrome + `agy`)

Boots a NixOS VM with Chrome (`127.0.0.1:9222`) wired to `agy` via `chrome-devtools-mcp`, mounts the current repo at `/sandbox`, and attaches a shell in your host terminal:

```sh
agent-vm                                      # shell in /sandbox + Chrome window
agent-vm -- agy                               # launch agy directly
agent-vm --fenced                             # allowlist egress proxy (/etc/agent-vm/policy.yaml)
agent-vm --policy /etc/openshell/policy.yaml  # fence using an OpenShell policy
agent-vm --ephemeral                          # throwaway disk deleted on exit
agent-vm --reset                              # reset saved disk for this repo
agent-vm connect                              # open another shell in the running VM
```

(Reopen Chrome inside the VM with `sandbox-chrome` if closed.)

## Codespaces & devcontainer

`./install.sh` bootstraps Nix (if absent) and activates `homeConfigurations.portable` (Zsh, tmux, Git, Neovim, `gh`, `specify`, and the 4 agent harnesses). Conflicting unmanaged files are backed up with a `.before-home-manager` suffix. It ends with `Dotfiles setup: succeeded` (exit 0) or `Dotfiles setup: failed (exit N)` (nonzero, on stderr).

- GitHub Codespaces: select `starfruit6000/nixos-config` under "Automatically install dotfiles" in [Codespaces settings](https://github.com/settings/codespaces). Setup logs are written to `/workspaces/.codespaces/.persistedshare/creation.log`. The install takes about 5 minutes and the tools only appear once it finishes. In a Codespace, `install.sh` records its state in `~/.local/state/dotfiles/install-status`; a shell opened meanwhile says the install is still running (via a block it appends to `~/.bashrc`, which Home Manager replaces when the install finishes), and when it ends it prints a notice to the terminals you have open (this can overwrite a full-screen program such as `vim`). Then run `exec bash -l`.
- CI: `.github/workflows/codespaces-dotfiles.yml` runs `scripts/codespaces/verify-install.sh` (install twice and require the `succeeded` line, then check the tools exist) twice: in the bare devcontainer image, and in the devcontainer built from `.devcontainer/devcontainer.json` with `CODESPACES=true`. Run the first locally with `docker run --rm -u vscode -v "$PWD":/src:ro <image> /src/scripts/codespaces/verify-install.sh`.
- Nightly CI: `.github/workflows/codespaces-nightly.yml` creates a real Codespace, requires the `succeeded` line in `creation.log` (so it fails if "Automatically install dotfiles" is off), checks the tools over SSH, and deletes the codespace (matched by its `dotfiles-ci-*` display name, so leaks from interrupted runs are swept too). It needs a `CODESPACES_CI_TOKEN` repository secret: a fine-grained PAT for `starfruit6000`, limited to this repository, with Codespaces (read and write) and Codespaces metadata (read) permissions.
- Local devcontainer: `.devcontainer/devcontainer.json` launches a stock Debian container with `sshd`. Inside the container, run:
  ```sh
  ./install.sh
  ```

## Automated PR review

Pull request review instructions live in [.github/copilot-instructions.md](.github/copilot-instructions.md) and `.github/instructions/` (`nix.instructions.md`, `vm.instructions.md`, `scripts.instructions.md`).

- **One-time GitHub setup**: Enable automatic Copilot code review in **Settings → Rules → Rulesets** (add/edit a branch ruleset targeting `main` and enable **"Automatically request Copilot code review"**). No extra API keys are required.
