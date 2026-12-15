# nixos-config

NixOS configuration for my workstation

## Hardware

| Component | Spec |
| :--- | :--- |
| Host | ThinkPad T14 Gen 3 |
| CPU | Intel Core i5-1235U |
| Memory | 40 GB DDR4 |
| Storage | WD Black SN7100 1TB |

## Bootstrap

```sh
# Boot the NixOS live ISO, connect to the network, and clone the repo
git clone https://github.com/starfruit6000/nixos-config.git && cd nixos-config

# Partition, encrypt, format, and mount at /mnt
sudo nix --experimental-features "nix-command flakes" run github:nix-community/disko -- --mode destroy,format,mount ./hosts/t14gen3-disko.nix

# Generate hardware-configuration.nix without filesystems (disko owns mounts/LUKS)
sudo nixos-generate-config --root /mnt --no-filesystems --show-hardware-config > hardware-configuration.nix

# Generate host SSH key and replace &root in .sops.yaml with the printed pubkey
sudo install -d -m 0755 /mnt/etc/ssh
sudo ssh-keygen -t ed25519 -N "" -C "root@t14gen3" -f /mnt/etc/ssh/ssh_host_ed25519_key
cat /mnt/etc/ssh/ssh_host_ed25519_key.pub

# Re-encrypt secrets/secrets.enc.yaml using the &admin key
SOPS_AGE_SSH_PRIVATE_KEY_FILE=/path/to/admin-key nix --experimental-features "nix-command flakes" run nixpkgs#sops -- updatekeys secrets/secrets.enc.yaml

# Install and reboot
git add hardware-configuration.nix .sops.yaml secrets/secrets.enc.yaml
sudo nixos-install --flake .#t14gen3
sudo reboot
```

## Commands

```sh
# Dry-run rebuild
nixos-rebuild dry-run --flake .

# Rebuild and switch
nixos-rebuild switch --elevate=sudo --flake .

# Update flake.lock
nix flake update

# Garbage-collect and optimize the Nix store
sudo nix-collect-garbage -d && sudo nix-store --optimize
```

```sh
sudo systemctl start dogs-local
sudo systemctl stop dogs-local
sudo systemctl start echoes-local
sudo systemctl stop echoes-local
```
