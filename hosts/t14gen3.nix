{ ... }:

{
  imports = [
    ../hardware-configuration.nix
    ./t14gen3-common.nix
  ];

  boot.loader.systemd-boot.enable = true;
  boot.loader.systemd-boot.configurationLimit = 2;
  boot.loader.efi.canTouchEfiVariables = true;

  boot.initrd.kernelModules = [
    "i915"
    "thunderbolt"
    "xhci_pci"
    "usbhid"
    "intel_pmc_mux"
    "ucsi_acpi"
    "typec"
  ];

  services.fwupd.enable = true;

  networking.hostName = "t14gen3";
}
