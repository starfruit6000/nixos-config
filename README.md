# nixos-config

Declarative NixOS + Home Manager configuration for `t14gen3` (ThinkPad), with `libvirtd` + `virt-manager` for local VMs.

## Commands

| Purpose | Command |
| :--- | :--- |
| Dry-run rebuild | `nixos-rebuild dry-run --flake .` |
| Rebuild and switch | `nixos-rebuild switch --elevate=sudo --flake .` |
| Update `flake.lock` | `nix flake update` |
| Garbage-collect & optimize Nix store | `sudo nix-collect-garbage -d && sudo nix-store --optimize` |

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
