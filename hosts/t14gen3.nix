{ config, lib, ... }:

{
  imports = [
    ../hardware-configuration.nix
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

  boot.kernelModules = [ "kvm-intel" ];
  boot.extraModprobeConfig = "options kvm_intel nested=1";

  virtualisation.libvirtd.enable = true;
  programs.virt-manager.enable = true;

  users.users.gorgonzola5000.extraGroups = [ "kvm" "libvirtd" ];

  services.fwupd.enable = true;

  networking.hostName = "t14gen3";

  services.tang = {
    enable = true;
    listenStream = [ "7500" ];
    ipAddressAllow = [ "any" ];
  };

  networking.firewall.allowedTCPPorts = [ 7500 ];

  networking.networkmanager.ensureProfiles = {
    environmentFiles = [ config.sops.templates."pbvpn.env".path ];
    profiles.pbvpn = {
      connection = {
        id = "pbvpn";
        type = "wireguard";
        interface-name = "pbvpn";
        autoconnect = false;
      };
      wireguard = {
        # Substituted at runtime; the private key never enters the Nix store.
        private-key = "$PBVPN_PRIVATE_KEY";
        private-key-flags = 0;
        peer-routes = true;
      };
      "wireguard-peer.xw0g3E3G7A/n8NnCu6YpK012CLijrqCU46CNurUMhgQ=" = {
        endpoint = "pbvpn.home.parents-basement.win:13231";
        allowed-ips = "10.2.137.0/24;";
        persistent-keepalive = 25;
      };
      ipv4 = {
        method = "manual";
        address1 = "10.5.137.4/24";
        never-default = true;
      };
      ipv6.method = "disabled";
    };
  };

  # With script activation, SOPS has already rendered secrets before services start.
  systemd.services.NetworkManager-ensure-profiles = lib.mkIf config.sops.useSystemdActivation {
    requires = [ "sops-install-secrets.service" ];
    after = [ "sops-install-secrets.service" ];
  };

  environment.variables = {
    SOPS_AGE_SSH_PRIVATE_KEY_FILE = "/etc/ssh/ssh_host_ed25519_key";
  };

  security.sudo.extraConfig = ''
    Defaults env_keep += "SOPS_AGE_SSH_PRIVATE_KEY_FILE"
  '';

  sops = {
    defaultSopsFile = ../secrets/secrets.enc.yaml;
    age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
    environment = {
      SOPS_AGE_SSH_PRIVATE_KEY_FILE = "/etc/ssh/ssh_host_ed25519_key";
    };

    secrets = {
      github_ssh_key = {
        path = "/home/gorgonzola5000/.ssh/id_ed25519";
        mode = "0600";
        owner = "gorgonzola5000";
      };
      pbvpn_private_key = { };
    };

    templates."pbvpn.env" = {
      content = ''
        PBVPN_PRIVATE_KEY=${config.sops.placeholder.pbvpn_private_key}
      '';
      mode = "0400";
      restartUnits = [ "NetworkManager-ensure-profiles.service" ];
    };
  };
}
