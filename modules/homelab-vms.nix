{
  inputs,
  lib,
  pkgs,
  ...
}:

let
  mkHomelabVm =
    name:
    let
      vm = inputs.homelab.nixosConfigurations.${name}.config.system.build.vm;
      monitor = "/run/${name}/monitor";
    in
    {
      description = "${name} NixOS VM";
      after = [ "network.target" ];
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
        StateDirectory = name;
        StateDirectoryMode = "0700";
        RuntimeDirectory = name;
        RuntimeDirectoryMode = "0700";
        UMask = "0077";
        ExecStart = "${vm}/bin/run-${name}-vm -monitor unix:${monitor},server=on,wait=off";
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
  systemd.services = lib.genAttrs [
    "dogs-local"
    "echoes-local"
  ] mkHomelabVm;
}
