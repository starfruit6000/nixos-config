{ config, pkgs, lib, ... }:

{
  home.username = "gorgonzola5000";
  home.homeDirectory = "/home/gorgonzola5000";

  home.stateVersion = "26.05";

  home.sessionVariables = {
    EDITOR = "nvim";
    VISUAL = "nvim";
    SUDO_EDITOR = "nvim";
    SOPS_AGE_SSH_PRIVATE_KEY_FILE = "/etc/ssh/ssh_host_ed25519_key";
    KUBECONFIG = lib.concatStringsSep ":" [
      "$HOME/.kube/animals-local"
      "$HOME/.kube/animals"
      "$HOME/.kube/meddle-local"
      "$HOME/.kube/meddle"
    ];
  };

  home.packages = [
    pkgs.htop
    pkgs.fastfetch
    pkgs.libreoffice
    pkgs.texliveFull
    pkgs.thunderbird
    pkgs.prismlauncher
    pkgs.gh
    pkgs.glab
    pkgs.opentofu
    pkgs.lima
    pkgs.vlc
    (pkgs.writeShellScriptBin "harness" (builtins.readFile ./scripts/harness))
  ];

  programs.tmux = {
    enable = true;
    mouse = true;
  };

  programs.zsh = {
    enable = true;
    initContent = ''
      umask 0002
    '';
    shellAliases.k = "kubectl";
  };

  programs.git = {
    enable = true;
    settings = {
      user = {
        name = "starfruit6000";
        email = "maciej@michalek.sh";
      };
      init.defaultBranch = "main";
      pull.rebase = true;
      url."git@gitlab.com:".insteadOf = "https://gitlab.com/";
      safe.directory = [
        "/var/lib/codex/repositories/nixos-config"
        "/var/lib/codex/repositories/kodekloud"
        "/var/lib/codex/repositories/homelab"
        "/var/lib/codex/repositories/resume"
      ];
    };
  }; 

  programs.neovim = {
    enable = true;
    defaultEditor = true;
    initLua = ''
      vim.opt.clipboard = "unnamedplus"
    '';
  };

  home.file.".ssh/id_ed25519.pub".source = ./id_ed25519.pub;

  programs.ssh = {
    enableDefaultConfig = false;
    enable = true;
    settings = {
      "Host gitlab.com" = {
        HostName = "gitlab.com";
        User = "git";
        IdentityFile = "~/.ssh/id_ed25519";
        IdentitiesOnly = true;
      };
      "Match User ansible" = {
        IdentityFile = "~/.ssh/ansible";
        IdentitiesOnly = true;
      };
    };
  };

  programs.firefox = {
    enable = true;
    profiles.default = {
      id = 0;
      isDefault = true;
    };
  };

  xdg.mimeApps = {
    enable = true;
    defaultApplications = {
      "application/pdf" = [ "firefox.desktop" ];
      "x-scheme-handler/http" = [ "firefox.desktop" ];
      "x-scheme-handler/https" = [ "firefox.desktop" ];
      "text/html" = [ "firefox.desktop" ];
      "application/xhtml+xml" = [ "firefox.desktop" ];
    };
  };

  # Keep the other terminal emulators installed, but show only Alacritty in app search.
  xdg.desktopEntries = {
    "org.gnome.Console" = {
      name = "Console";
      exec = "kgx";
      noDisplay = true;
    };
    xterm = {
      name = "XTerm";
      exec = "xterm";
      noDisplay = true;
    };
  };

  programs.k9s.enable = true;
  programs.ripgrep.enable = true;
  programs.alacritty.enable = true;
}
