#!/usr/bin/env bash
# End-to-end test for the isolated Ubuntu 26.04 LTS QEMU VM (modules/dev-vm.nix):
#   1. Downloads (or reuses cached) pinned Ubuntu cloud image from modules/dev-vm.nix.
#   2. Boots a throwaway QEMU VM with cloud-init (loopback SSH + SPICE, zero host mounts).
#   3. Verifies guest isolation (no 9p/virtiofs/sshfs mounts, AllowAgentForwarding no, PasswordAuthentication no).
#   4. Copies the current checkout over scp and verifies ./install.sh x2 + check-tools.sh.
set -euo pipefail

repo_root="$(cd -- "$(dirname -- "$0")/../.." && pwd -P)"
ssh_port="${VM_TEST_SSH_PORT:-2223}"
spice_port="${VM_TEST_SPICE_PORT:-5931}"
cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}/dev-vm-test"
work="$(mktemp -d)"
vm_pid=""

cleanup() {
    if [ -n "$vm_pid" ] && kill -0 "$vm_pid" 2>/dev/null; then
        kill "$vm_pid" 2>/dev/null || true
        wait "$vm_pid" 2>/dev/null || true
    fi
    rm -rf -- "$work"
}
trap cleanup EXIT INT TERM

image_url="$(sed -nE 's/^[[:space:]]*url = "([^"]+)";/\1/p' "$repo_root/modules/dev-vm.nix" | head -n1)"
image_sha256="$(sed -nE 's/^[[:space:]]*sha256 = "([^"]+)";/\1/p' "$repo_root/modules/dev-vm.nix" | head -n1)"
[ -n "$image_url" ] && [ -n "$image_sha256" ] || { echo "error: could not parse image url/sha256 from modules/dev-vm.nix" >&2; exit 1; }

mkdir -p "$cache_dir"
base_img="$cache_dir/$(basename "$image_url")"
if [ ! -f "$base_img" ] || ! printf '%s  %s\n' "$image_sha256" "$base_img" | sha256sum --check --status; then
    echo "[vm-test] Downloading $image_url..." >&2
    curl -fsSL "$image_url" -o "$base_img.tmp"
    printf '%s  %s\n' "$image_sha256" "$base_img.tmp" | sha256sum --check --status
    mv "$base_img.tmp" "$base_img"
fi

qemu-img create -q -f qcow2 -F qcow2 -b "$base_img" "$work/disk.qcow2" 20G
ssh-keygen -q -t ed25519 -N "" -C "dev-vm-test" -f "$work/id_ed25519"
pub_key="$(cat "$work/id_ed25519.pub")"

mkdir -p "$work/cidata"
cat > "$work/cidata/user-data" <<EOF
#cloud-config
users:
  - name: dev
    shell: /bin/bash
    groups: [sudo]
    sudo: ALL=(ALL) NOPASSWD:ALL
    lock_passwd: true
    ssh_authorized_keys:
      - $pub_key
ssh_pwauth: false
write_files:
  - path: /etc/ssh/sshd_config.d/99-isolation.conf
    content: |
      PasswordAuthentication no
      PermitRootLogin no
      AllowAgentForwarding no
      X11Forwarding no
package_update: true
packages: [ca-certificates, curl, git, xz-utils]
runcmd:
  - [sh, -c, "systemctl reload ssh || systemctl restart ssh"]
EOF
printf 'instance-id: dev-vm-test\nlocal-hostname: dev-vm-test\n' > "$work/cidata/meta-data"
genisoimage -quiet -output "$work/cidata.iso" -volid cidata -joliet -rock \
    "$work/cidata/user-data" "$work/cidata/meta-data"

accel_args=(-machine q35,accel=tcg -cpu max)
if [ -r /dev/kvm ] && [ -w /dev/kvm ]; then
    accel_args=(-machine q35,accel=kvm -cpu host)
fi

echo "[vm-test] Booting Ubuntu 26.04 LTS QEMU VM on 127.0.0.1:$ssh_port..." >&2
qemu-system-x86_64 \
    -name dev-vm-test \
    "${accel_args[@]}" \
    -smp 4 \
    -m 8192 \
    -display none \
    -vga virtio \
    -spice "port=$spice_port,addr=127.0.0.1,disable-ticketing=on" \
    -serial "file:$work/console.log" \
    -drive "file=$work/disk.qcow2,format=qcow2,if=virtio,cache=writeback" \
    -drive "file=$work/cidata.iso,format=raw,media=cdrom,readonly=on" \
    -netdev "user,id=net0,hostfwd=tcp:127.0.0.1:${ssh_port}-:22" \
    -device virtio-net-pci,netdev=net0 \
    >"$work/qemu.log" 2>&1 &
vm_pid=$!

ssh_opts=(
    -F /dev/null
    -i "$work/id_ed25519"
    -o IdentitiesOnly=yes
    -o BatchMode=yes
    -o StrictHostKeyChecking=no
    -o UserKnownHostsFile=/dev/null
    -o LogLevel=ERROR
    -o ConnectTimeout=5
)
vm_ssh() { ssh "${ssh_opts[@]}" -p "$ssh_port" dev@127.0.0.1 "$@"; }

ready=false
for _ in $(seq 1 90); do
    if ! kill -0 "$vm_pid" 2>/dev/null; then
        echo "error: QEMU exited early:" >&2
        cat "$work/qemu.log" >&2 || true
        exit 1
    fi
    if vm_ssh true >/dev/null 2>&1; then
        ready=true
        break
    fi
    sleep 2
done
[ "$ready" = true ] || { echo "error: timed out waiting for SSH on 127.0.0.1:$ssh_port" >&2; tail -n 50 "$work/console.log" >&2 || true; exit 1; }

echo "[vm-test] Waiting for cloud-init to finish..." >&2
vm_ssh 'cloud-init status --wait >/dev/null'

echo "[vm-test] Verifying guest isolation invariants..." >&2
vm_ssh 'bash -euo pipefail -c '\''
    if grep -E " (9p|virtiofs|fuse\.sshfs) " /proc/mounts; then
        echo "error: unexpected host filesystem mount in /proc/mounts" >&2
        exit 1
    fi
    sshd_cfg="$(sudo sshd -T)"
    grep -qx "allowagentforwarding no" <<< "$sshd_cfg"
    grep -qx "passwordauthentication no" <<< "$sshd_cfg"
    [ ! -e "$HOME/.ssh/id_ed25519" ]
'\'''

# Verify server refuses SSH agent forwarding even if client passes -A.
if ssh-agent bash -euo pipefail -c '
    ssh -A -F /dev/null -i "$1" -o IdentitiesOnly=yes -o BatchMode=yes \
        -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR \
        -p "$2" dev@127.0.0.1 "test -z \"\${SSH_AUTH_SOCK:-}\""
' _ "$work/id_ed25519" "$ssh_port"; then
    echo "[vm-test] Guest sshd blocked SSH agent forwarding OK" >&2
else
    echo "error: SSH_AUTH_SOCK was forwarded into guest despite AllowAgentForwarding no" >&2
    exit 1
fi

echo "[vm-test] Copying checkout over scp (no host mount) and running verify-install.sh..." >&2
tar -C "$repo_root" --exclude='.git' --exclude='result' --exclude='result-*' --exclude='*.qcow2' \
    -czf "$work/repo.tar.gz" .
scp "${ssh_opts[@]}" -P "$ssh_port" "$work/repo.tar.gz" dev@127.0.0.1:/tmp/repo.tar.gz

vm_ssh 'bash -euo pipefail -c '\''
    rm -rf /tmp/repo-src && mkdir -p /tmp/repo-src
    tar -xzf /tmp/repo.tar.gz -C /tmp/repo-src && rm -f /tmp/repo.tar.gz
    /tmp/repo-src/scripts/codespaces/verify-install.sh
'\'''

echo "[vm-test] Verifying tools in a fresh login shell..." >&2
vm_ssh 'bash -lc '\''cd "$HOME/dotfiles" && ./scripts/codespaces/check-tools.sh'\'''

echo "[vm-test] End-to-end Ubuntu 26.04 LTS QEMU VM test passed." >&2
