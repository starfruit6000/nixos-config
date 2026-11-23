{ pkgs, ... }:

{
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

  networking.networkmanager.enable = true;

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
  };

  system.stateVersion = "26.05";
  nix.settings.experimental-features = [ "nix-command" "flakes" ];
}
