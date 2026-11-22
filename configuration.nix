{ config, lib, pkgs, ... }:

{
  imports =
    [
      ./hardware-configuration.nix
    ];
  
  users.users.gorgonzola5000 = {
    isNormalUser = true;
    shell = pkgs.zsh;
    createHome = true;
    homeMode = "0700";
    extraGroups = [ "wheel" "networkmanager" "audio" "video" "codex" ];
  };

  users.groups.codex = {};
  users.users.codex = {
    isSystemUser = true;
    group = "codex";
    home = "/var/lib/codex";
    createHome = true;
    homeMode = "0770";
    shell = pkgs.zsh;
  };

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

  services.tang = {
    enable = true;
    listenStream = [ "7500" ];
    ipAddressAllow = [ "any" ];
  };

  networking.firewall.allowedTCPPorts = [ 7500 ];

  networking.hostName = "t14gen3";

  networking.networkmanager = {
    enable = true;
    ensureProfiles = {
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
  };

  # With script activation, SOPS has already rendered secrets before services start.
  systemd.services.NetworkManager-ensure-profiles = lib.mkIf config.sops.useSystemdActivation {
    requires = [ "sops-install-secrets.service" ];
    after = [ "sops-install-secrets.service" ];
  };

  time.timeZone = "Europe/Warsaw";

  i18n.defaultLocale = "en_US.UTF-8";
  i18n.extraLocaleSettings = {
    LC_TIME = "en_DK.UTF-8";
  };
  console.useXkbConfig = true;
  services.xserver.enable = true;
  services.xserver.xkb.layout = "pl";
  services.xserver.xkb.options = "lv3:ralt_switch,eurosign:e,caps:escape";

  services.displayManager.sddm.enable = true;
  services.desktopManager.plasma6.enable = true;
  services.desktopManager.gnome = {
    enable = true;
    extraGSettingsOverrides = ''
      [org.gnome.desktop.input-sources]
      sources=[('xkb', 'pl')]
    '';
    extraGSettingsOverridePackages = [ pkgs.gsettings-desktop-schemas ];
  };

  # Both desktops provide a default SSH password helper; select one explicitly.
  programs.ssh.askPassword = "${pkgs.kdePackages.ksshaskpass}/bin/ksshaskpass";

  programs.firefox.enable = true;

  programs.neovim = {
     enable = true;
     defaultEditor = true;
  };

  programs.zsh.enable = true;

  programs.nix-ld = {
    enable = true;
    libraries = with pkgs; [
      openssl
    ];
  };

  environment.systemPackages = with pkgs; [
    tree
    wget
    git
    wl-clipboard
    efibootmgr
    sops
    age
    libsecret
    intel-gpu-tools
    pciutils
    kubectl
    fluxcd
    velero
    # azure-cli
    just
    fwupd
    wireguard-tools
    codex
    bazel
    gcc
    (google-cloud-sdk.withExtraComponents [
      google-cloud-sdk.components.gke-gcloud-auth-plugin
    ])
    devcontainer
  ];

  virtualisation.podman.enable = true;
  virtualisation.containers.enable = true;

  nix.gc = {
    automatic = true;
    dates = "weekly";
    persistent = true;
    options = "--delete-older-than 30d";
  }

  environment.variables = {
    SOPS_AGE_SSH_PRIVATE_KEY_FILE = "/etc/ssh/ssh_host_ed25519_key";
  };

  security.sudo.extraConfig = ''
    Defaults env_keep += "SOPS_AGE_SSH_PRIVATE_KEY_FILE"
  '';

  sops = {
    defaultSopsFile = ./secrets/secrets.enc.yaml;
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
      pbvpn_private_key = {};
    };

    templates."pbvpn.env" = {
      content = ''
        PBVPN_PRIVATE_KEY=${config.sops.placeholder.pbvpn_private_key}
      '';
      mode = "0400";
      restartUnits = [ "NetworkManager-ensure-profiles.service" ];
    };
  };

  system.stateVersion = "26.05";
  nix.settings.experimental-features = [ "nix-command" "flakes" ];
}
