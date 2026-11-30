{ config, lib, pkgs, modulesPath, ... }:

let
  cfg = config.agentVm;

  proxyBridge = pkgs.writeShellScript "agent-vm-proxy-bridge" ''
    exec ${pkgs.socat}/bin/socat - TCP:127.0.0.1:3128
  '';

  chromeProxyFlag = lib.optionalString cfg.fenced
    "--proxy-server=http://10.0.2.100:3128";

  sandboxChrome = pkgs.writeShellScriptBin "sandbox-chrome" ''
    exec ${pkgs.google-chrome}/bin/google-chrome-stable \
      --remote-debugging-port=9222 \
      --remote-debugging-address=127.0.0.1 \
      --remote-allow-origins=* \
      --user-data-dir="$HOME/.chrome-profile" \
      --password-store=basic \
      --no-first-run \
      --no-default-browser-check \
      --disable-dev-shm-usage \
      --start-maximized \
      ${chromeProxyFlag} \
      "$@"
  '';
in
{
  imports = [
    "${modulesPath}/virtualisation/qemu-vm.nix"
  ];

  options.agentVm.fenced = lib.mkEnableOption "OpenShell-style default-deny egress proxy";

  config = {
    system.stateVersion = "26.05";
    networking.hostName = "agent-vm";

    nix.settings.experimental-features = [ "nix-command" "flakes" ];

    time.timeZone = "Europe/Warsaw";
    i18n.defaultLocale = "en_US.UTF-8";
    i18n.extraLocaleSettings = {
      LC_TIME = "en_DK.UTF-8";
    };
    console.useXkbConfig = true;

    # --- VM Hardware & Desktop Window (tuned for t14gen3 Intel i915 + KVM) ---
    hardware.graphics.enable = true;

    virtualisation = {
      memorySize = 6144;
      cores = 6;
      diskSize = 12288;
      graphics = true;
      resolution = { x = 1440; y = 900; };

      forwardPorts = lib.mkIf (!cfg.fenced) [
        { from = "host"; host.address = "127.0.0.1"; host.port = 2223; guest.port = 22; }
        { from = "host"; host.address = "127.0.0.1"; host.port = 9222; guest.port = 9223; }
      ];

      qemu = {
        options = [
          "-cpu host"
          "-vga none"
          "-device virtio-vga-gl"
          "-display gtk,gl=on,zoom-to-fit=on"
          # Host <-> VM clipboard copy/paste
          "-chardev qemu-vdagent,id=ch1,name=vdagent,clipboard=on"
          "-device virtio-serial-pci"
          "-device virtserialport,chardev=ch1,id=ch1,name=com.redhat.spice.0"
        ];

        networkingOptions = lib.mkIf cfg.fenced (lib.mkForce [
          "-net nic,netdev=user.0,model=virtio"
          "-netdev user,id=user.0,restrict=on,hostfwd=tcp:127.0.0.1:2223-:22,hostfwd=tcp:127.0.0.1:9222-:9223,guestfwd=tcp:10.0.2.100:3128-cmd:${proxyBridge}"
        ]);
      };
    };

    networking.proxy = lib.mkIf cfg.fenced {
      default = "http://10.0.2.100:3128";
      noProxy = "127.0.0.1,localhost";
    };

    services.qemuGuest.enable = true;
    services.spice-vdagentd.enable = true;

    # --- Scoped Host Repo Mount (/sandbox) ---
    # Must use virtualisation.fileSystems because qemu-vm.nix replaces top-level
    # fileSystems with lib.mkVMOverride (priority 10).
    boot.initrd.kernelModules = [ "9p" "9pnet_virtio" ];
    boot.kernelModules = [ "qemu_fw_cfg" ];
    virtualisation.fileSystems."/sandbox" = {
      device = "sandbox";
      fsType = "9p";
      options = [
        "trans=virtio"
        "version=9p2000.L"
        "msize=524288"
        "rw"
        "nofail"
      ];
    };

    # --- Sandbox User (HOME=/home/sandbox so dotfiles/Chrome/agy stay out of /sandbox repo) ---
    programs.zsh = {
      enable = true;
      interactiveShellInit = ''
        if [ -d /sandbox ] && [ "$PWD" = "$HOME" ]; then
          cd /sandbox
        fi
      '';
    };
    programs.neovim = {
      enable = true;
      defaultEditor = true;
    };
    programs.nix-ld = {
      enable = true;
      libraries = with pkgs; [ openssl ];
    };

    users.users.sandbox = {
      isNormalUser = true;
      uid = 1000;
      home = "/home/sandbox";
      createHome = true;
      shell = pkgs.zsh;
      extraGroups = [ "wheel" "video" ];
      initialPassword = "sandbox";
      openssh.authorizedKeys.keyFiles = [ ../id_ed25519.pub ];
    };

    security.sudo.wheelNeedsPassword = false;

    # --- Lightweight Desktop (XFCE) + Auto-Login ---
    services.xserver = {
      enable = true;
      xkb = {
        layout = "pl";
        options = "lv3:ralt_switch,eurosign:e,caps:escape";
      };
      desktopManager.xfce.enable = true;
      displayManager = {
        lightdm.enable = true;
        sessionCommands = ''
          ${pkgs.xset}/bin/xset s off -dpms s noblank || true
        '';
      };
    };

    services.displayManager = {
      defaultSession = "xfce";
      autoLogin = {
        enable = true;
        user = "sandbox";
      };
    };

    programs.xfconf.enable = true;

    # Auto-launch Google Chrome (ready for agy); terminal attaches directly in your host terminal
    environment.etc."xdg/autostart/sandbox-chrome.desktop".text = ''
      [Desktop Entry]
      Type=Application
      Name=Sandbox Chrome
      Comment=Google Chrome wired for agy browser access
      Exec=${sandboxChrome}/bin/sandbox-chrome
      Terminal=false
      X-GNOME-Autostart-enabled=true
    '';

    # Expose Chrome's loopback remote-debugging port (127.0.0.1:9222) to QEMU hostfwd (9223)
    systemd.services.chrome-debug-bridge = {
      description = "Bridge QEMU hostfwd port 9223 to Chrome loopback debugging port 9222";
      after = [ "network.target" ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        ExecStart = "${pkgs.socat}/bin/socat TCP-LISTEN:9223,bind=0.0.0.0,reuseaddr,fork TCP:127.0.0.1:9222";
        Restart = "always";
        RestartSec = "1s";
      };
    };

    # Materialize host-generated SSH public key passed via QEMU fw_cfg before sshd starts
    systemd.services.agent-vm-ssh-key = {
      description = "Install host-generated SSH key from QEMU fw_cfg";
      before = [ "sshd.service" ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig.Type = "oneshot";
      script = ''
        ${pkgs.kmod}/bin/modprobe qemu_fw_cfg || true
        for src in \
          /sys/firmware/qemu_fw_cfg/by_name/opt/agent-vm/authorized_keys/raw \
          /sys/firmware/qemu_fw_cfg/by_name/agent-vm/authorized_keys/raw; do
          if [ -r "$src" ]; then
            install -m 0644 -o root -g root "$src" /run/agent-vm-authorized-keys
            exit 0
          fi
        done
      '';
    };

    # --- SSH Access (passwordless via fw_cfg key + repo id_ed25519.pub) ---
    services.openssh = {
      enable = true;
      authorizedKeysFiles = lib.mkForce [
        "/run/agent-vm-authorized-keys"
        "/etc/ssh/authorized_keys.d/%u"
        "%h/.ssh/authorized_keys"
      ];
      settings = {
        PasswordAuthentication = true;
        PermitRootLogin = "no";
        # Loopback-only hostfwd comes from 10.0.2.2; don't penalize boot readiness probes
        PerSourcePenalties = "no";
      };
    };

    systemd.services.sshd = {
      after = [ "agent-vm-ssh-key.service" ];
      wants = [ "agent-vm-ssh-key.service" ];
    };

    networking.firewall.allowedTCPPorts = [ 22 9223 ];

    # --- Packages Inside the Agent VM ---
    environment.systemPackages = with pkgs; [
      sandboxChrome
      google-chrome
      git
      curl
      jq
      ripgrep
      just
      socat
      nodejs
      python3
      wl-clipboard
      xclip
    ];
  };
}
