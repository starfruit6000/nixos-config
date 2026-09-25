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
      "$HOME/repositories/homelab/sops/meddle/kube_config"
      "$HOME/repositories/homelab/sops/meddle-local/kube_config"
      "$HOME/repositories/homelab/sops/animals/kube_config"
      "$HOME/repositories/homelab/sops/animals-local/kube_config"
    ];
  };

  home.packages = [
    pkgs.htop
    pkgs.fastfetch
    pkgs.libreoffice
  ];

  programs.zsh.enable = true;

  programs.git = {
    enable = true;
    settings = {
      user = {
        name = "starfruit6000";
        email = "maciej@michalek.sh";
      };
      init.defaultBranch = "main";
      pull.rebase = true;
      safe.directory = "/var/lib/codex/repositories/nixos-config";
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

  programs.k9s.enable = true;
}
