{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:

let
  bridge = "virbr0";
  ip = lib.getExe' pkgs.iproute2 "ip";
  virsh = lib.getExe' config.virtualisation.libvirtd.package "virsh";

  vms = {
    dogs-local = {
      tap = "tap-dogs";
      mac = "52:54:00:10:ca:01";
    };
    echoes-local = {
      tap = "tap-echoes";
      mac = "52:54:00:10:ca:02";
    };
  };

  mkHomelabVm =
    name:
    { tap, mac }:
    let
      vm = inputs.homelab.nixosConfigurations.${name}.config.system.build.vm;
      monitor = "/run/${name}/monitor";
      uidFile = "/run/${name}/uid";

      recordUid = pkgs.writeShellScript "${name}-record-uid" ''
        ${pkgs.coreutils}/bin/id -u > ${uidFile}
      '';

      setupTap = pkgs.writeShellScript "${name}-setup-tap" ''
        set -euo pipefail

        uid=$(<${uidFile})
        ${pkgs.coreutils}/bin/rm -f ${uidFile}
        if [[ ! "$uid" =~ ^[1-9][0-9]*$ ]]; then
          echo "Invalid dynamic UID for ${name}: $uid" >&2
          exit 1
        fi

        if ${ip} link show dev ${tap} >/dev/null 2>&1; then
          echo "Refusing to replace existing interface ${tap}" >&2
          exit 1
        fi

        if ! ${ip} link show dev ${bridge} >/dev/null 2>&1; then
          ${virsh} --connect qemu:///system net-start default \
            || ${ip} link show dev ${bridge} >/dev/null 2>&1
        fi

        ${ip} tuntap add dev ${tap} mode tap user "$uid" vnet_hdr
        # Tag before attaching so a failed bridge operation can be cleaned up.
        ${ip} link set dev ${tap} alias "$INVOCATION_ID"
        ${ip} link set dev ${tap} master ${bridge} up
      '';

      cleanupTap = pkgs.writeShellScript "${name}-cleanup-tap" ''
        set -euo pipefail

        # ExecStopPost also runs if setup failed before we created the TAP.
        aliasFile=/sys/class/net/${tap}/ifalias
        if [[ -r "$aliasFile" && "$(<"$aliasFile")" == "$INVOCATION_ID" ]]; then
          ${ip} link del dev ${tap}
        fi
      '';
    in
    {
      description = "${name} NixOS VM";
      after = [
        "network.target"
        "libvirtd.service"
      ];
      wants = [ "libvirtd.service" ];
      restartIfChanged = false;

      environment = {
        NIX_DISK_IMAGE = "/var/lib/${name}/${name}.qcow2";
        NIX_TANK_IMAGE = "/var/lib/${name}/${name}.tank.qcow2";
      };

      preStart = ''
        if [[ ! -e "$NIX_TANK_IMAGE" ]]; then
          tmp=$(mktemp "$NIX_TANK_IMAGE.XXXXXX")
          trap 'rm -f "$tmp"' EXIT
          ${pkgs.qemu-utils}/bin/qemu-img create -f qcow2 "$tmp" 64G
          ln -T "$tmp" "$NIX_TANK_IMAGE"
        elif [[ ! -f "$NIX_DISK_IMAGE" ]]; then
          echo "Missing VM root disk containing the tank key: $NIX_DISK_IMAGE" >&2
          exit 1
        fi
      '';

      serviceConfig = {
        DynamicUser = true;
        SupplementaryGroups = [ "kvm" ];
        # Unprivileged virtiofsd keeps an O_PATH FD per cached /nix/store inode and
        # cannot raise its hard limit above systemd's 1024:524288 default.
        LimitNOFILE = 1048576;
        StateDirectory = name;
        StateDirectoryMode = "0700";
        RuntimeDirectory = name;
        RuntimeDirectoryMode = "0700";
        UMask = "0077";
        # Set up networking before preStart creates the tank image. Otherwise a
        # failed first start leaves a tank without the root disk holding its key.
        ExecStartPre = lib.mkBefore [
          "${recordUid}"
          "+${setupTap}"
        ];
        ExecStart = lib.concatStringsSep " " [
          "${vm}/bin/run-${name}-vm"
          "-monitor unix:${monitor},server=on,wait=off"
          "-netdev tap,id=${bridge},ifname=${tap},script=no,downscript=no"
          "-device virtio-net-pci,netdev=${bridge},mac=${mac}"
        ];
        ExecStopPost = "+${cleanupTap}";
        TimeoutStopSec = "2min";
      };

      # Keep QEMU and virtiofsd alive while the guest flushes its disk and powers off.
      preStop = ''
        if [ -n "$MAINPID" ] && [ -S ${monitor} ]; then
          echo system_powerdown | ${pkgs.socat}/bin/socat - UNIX-CONNECT:${monitor}
          ${pkgs.coreutils}/bin/tail --pid="$MAINPID" -f /dev/null
        fi
      '';
    };
in
{
  assertions = [
    {
      assertion = config.virtualisation.libvirtd.enable;
      message = "modules/homelab-vms.nix requires virtualisation.libvirtd.enable = true for ${bridge}.";
    }
  ]
  ++ lib.mapAttrsToList (name: vm: {
    assertion = builtins.stringLength vm.tap <= 15;
    message = "TAP interface name '${vm.tap}' for ${name} exceeds Linux IFNAMSIZ (15 characters).";
  }) vms;

  systemd.services = lib.mapAttrs mkHomelabVm vms;
}
