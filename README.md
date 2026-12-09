# nixos-config

Declarative NixOS + Home Manager configuration for `t14gen3` (ThinkPad), an always-on isolated Ubuntu LTS development VM (QEMU + `cloud-init`), and portable dotfiles for GitHub Codespaces.

## Commands (`make`)

| Command | Purpose |
| :--- | :--- |
| `make test` | Dry-run `nixos-rebuild` for the current host |
| `make switch` | Rebuild and switch the current host |
| `make update` | Update `flake.lock` |
| `make gc` | Garbage-collect and optimize the Nix store |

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

## Isolated Ubuntu VM (`modules/dev-vm.nix`)

Always-on **Ubuntu 26.04 LTS** QEMU VM (`dev-vm.service`) with loopback SPICE display (`127.0.0.1:5930`), zero host filesystem sharing, `AllowAgentForwarding no`, and `./install.sh` dotfiles + AI CLIs (`opencode`, `agy`, `codex`, `copilot`). Runs as unprivileged user `dev-vm` with `ProtectHome = true` and `ProtectSystem = "strict"`.

```sh
ssh dev-vm                              # SSH in (first boot takes ~5 minutes for ./install.sh)
remote-viewer spice://127.0.0.1:5930    # attach SPICE display viewer
systemctl status dev-vm                 # service status
journalctl -u dev-vm -f                 # systemd logs
```
To reset the VM fresh: `sudo systemctl stop dev-vm && sudo rm -f /var/lib/dev-vm/disk.qcow2 && sudo systemctl start dev-vm`.

**Manual GitHub auth (feature-branch-only pushing):** protect `main` with a GitHub Repository Ruleset (require PRs, block force pushes/deletion, no bypass), create a repo-scoped fine-grained PAT (`Contents` + `Pull Requests` read/write), then inside the VM run:
```sh
gh auth login --git-protocol https --with-token
gh auth setup-git
```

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
