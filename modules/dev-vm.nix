{ lib, pkgs, ... }:

let
  baseImage = pkgs.fetchurl {
    url = "https://cloud-images.ubuntu.com/releases/resolute/release-20261016/ubuntu-26.04-server-cloudimg-amd64.img";
    sha256 = "5645d0318ad21f643ebb1ac4567514620e9893380b07b0201fda163baa5b7eb5";
  };

  cidataIso = pkgs.runCommand "dev-vm-cidata.iso" { nativeBuildInputs = [ pkgs.cdrkit ]; } ''
    mkdir src
    cat > src/user-data <<'EOF'
    #cloud-config
    users:
      - name: dev
        shell: /bin/bash
        groups: [sudo]
        sudo: ALL=(ALL) NOPASSWD:ALL
        lock_passwd: true
        ssh_authorized_keys:
          - ${lib.trim (builtins.readFile ../id_ed25519.pub)}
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
      - [su, "-", "dev", "-c", "[ -d ~/dotfiles/.git ] || { rm -rf ~/dotfiles && git clone --depth 1 https://github.com/starfruit6000/nixos-config.git ~/dotfiles; }; ~/dotfiles/install.sh"]
    EOF
    printf 'instance-id: dev-vm\nlocal-hostname: dev-vm\n' > src/meta-data
    genisoimage -output "$out" -volid cidata -joliet -rock src/user-data src/meta-data
  '';
in
{
  environment.systemPackages = [ pkgs.virt-viewer ];

  users.users.dev-vm = {
    isSystemUser = true;
    group = "dev-vm";
    extraGroups = [ "kvm" ];
    home = "/var/lib/dev-vm";
  };
  users.groups.dev-vm = { };

  systemd.services.dev-vm = {
    description = "Ubuntu 26.04 LTS dev VM";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      User = "dev-vm";
      Group = "dev-vm";
      SupplementaryGroups = [ "kvm" ];
      StateDirectory = "dev-vm";
      StateDirectoryMode = "0700";
      ExecStartPre = pkgs.writeShellScript "dev-vm-init" ''
        set -euo pipefail
        [ -f /var/lib/dev-vm/disk.qcow2 ] && exit 0
        ${pkgs.qemu_kvm}/bin/qemu-img convert -O qcow2 ${baseImage} /var/lib/dev-vm/disk.qcow2.tmp
        ${pkgs.qemu_kvm}/bin/qemu-img resize /var/lib/dev-vm/disk.qcow2.tmp 40G
        mv /var/lib/dev-vm/disk.qcow2.tmp /var/lib/dev-vm/disk.qcow2
      '';
      ExecStart = "${pkgs.qemu_kvm}/bin/qemu-system-x86_64 -name dev-vm -machine q35,accel=kvm -cpu host -smp 4 -m 8192 -display none -vga virtio -spice port=5930,addr=127.0.0.1,disable-ticketing=on -serial none -drive file=/var/lib/dev-vm/disk.qcow2,format=qcow2,if=virtio,cache=writeback -drive file=${cidataIso},format=raw,media=cdrom,readonly=on -netdev user,id=net0,hostfwd=tcp:127.0.0.1:2222-:22 -device virtio-net-pci,netdev=net0";
      Restart = "on-failure";
      RestartSec = "5s";
      ProtectHome = true;
      ProtectSystem = "strict";
      PrivateTmp = true;
      NoNewPrivileges = true;
    };
  };
}
