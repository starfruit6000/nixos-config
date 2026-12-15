{ inputs, pkgs, ... }:

let
  vm = inputs.homelab.nixosConfigurations.dogs-local.config.system.build.vm;
  monitor = "/run/dogs-local/monitor";
in
{
  systemd.services.dogs-local = {
    description = "dogs-local NixOS VM";
    after = [ "network.target" ];
    restartIfChanged = false;

    environment.NIX_DISK_IMAGE = "/var/lib/dogs-local/dogs-local.qcow2";

    serviceConfig = {
      DynamicUser = true;
      SupplementaryGroups = [ "kvm" ];
      StateDirectory = "dogs-local";
      StateDirectoryMode = "0700";
      RuntimeDirectory = "dogs-local";
      RuntimeDirectoryMode = "0700";
      UMask = "0077";
      ExecStart = "${vm}/bin/run-dogs-local-vm -monitor unix:${monitor},server=on,wait=off";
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
}
