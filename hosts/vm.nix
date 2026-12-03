{ config, lib, pkgs, modulesPath, ... }:

{
  imports = [
    "${modulesPath}/virtualisation/qemu-vm.nix"
    ./t14gen3-common.nix
  ];

  networking.hostName = "t14gen3-vm";

  users.users.gorgonzola5000 = {
    initialPassword = "test";
    openssh.authorizedKeys.keyFiles = [ ../id_ed25519.pub ];
  };
  security.sudo.wheelNeedsPassword = false;

  services.openssh = {
    enable = true;
    openFirewall = true;
    settings = {
      PasswordAuthentication = true;
      PerSourcePenalties = "no";
    };
  };

  services.qemuGuest.enable = true;
  services.spice-vdagentd.enable = true;

  # Materialize the host SSH Ed25519 key passed at runtime via QEMU fw_cfg
  # before sops-nix decrypts secrets (the private key never enters /nix/store).
  boot.kernelModules = [ "qemu_fw_cfg" ];

  system.activationScripts.vmHostSshKey = {
    deps = [ "etc" "specialfs" ];
    text = ''
      ${pkgs.kmod}/bin/modprobe qemu_fw_cfg || true
      for src in \
        /sys/firmware/qemu_fw_cfg/by_name/opt/vm/ssh_host_ed25519_key/raw \
        /sys/firmware/qemu_fw_cfg/by_name/vm/ssh_host_ed25519_key/raw; do
        if [ -r "$src" ]; then
          ${pkgs.coreutils}/bin/install -d -m 0755 /etc/ssh
          ${pkgs.coreutils}/bin/install -m 0600 -o root -g root "$src" /etc/ssh/ssh_host_ed25519_key
          ${pkgs.openssh}/bin/ssh-keygen -y -f /etc/ssh/ssh_host_ed25519_key > /etc/ssh/ssh_host_ed25519_key.pub
          ${pkgs.coreutils}/bin/chmod 0644 /etc/ssh/ssh_host_ed25519_key.pub
          break
        fi
      done
    '';
  };

  system.activationScripts.setupSecrets = lib.mkIf (!config.sops.useSystemdActivation) {
    deps = [ "vmHostSshKey" ];
  };

  virtualisation = {
    memorySize = 6144;
    cores = 4;
    diskSize = 24576;
    qemu.options = [
      "-cpu host"
      # Host <-> VM clipboard copy/paste
      "-chardev qemu-vdagent,id=ch1,name=vdagent,clipboard=on"
      "-device virtio-serial-pci"
      "-device virtserialport,chardev=ch1,id=ch1,name=com.redhat.spice.0"
    ];
    forwardPorts = [
      {
        from = "host";
        host.address = "127.0.0.1";
        host.port = 2222;
        guest.port = 22;
      }
    ];
  };
}
