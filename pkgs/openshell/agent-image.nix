{ pkgs, lib, includeKvm ? false }:

let
  agentPackages = import ../../dotfiles/agents/packages.nix { inherit pkgs; };
  mkPolicyYaml = import ./policy.nix { inherit lib; };

  policyFile = pkgs.writeTextDir "etc/openshell/policy.yaml" (mkPolicyYaml includeKvm);

  nixConf = pkgs.writeTextDir "etc/nix/nix.conf" ''
    experimental-features = nix-command flakes
    sandbox = false
    build-users-group =
  '';

  passwdFile = pkgs.writeTextDir "etc/passwd" ''
    root:x:0:0:root:/root:/bin/sh
    sandbox:x:1000:1000:Sandbox User:/sandbox:/bin/bash
  '';

  groupFile = pkgs.writeTextDir "etc/group" ''
    root:x:0:
    sandbox:x:1000:
  '';

  nsswitchFile = pkgs.writeTextDir "etc/nsswitch.conf" ''
    passwd: files
    group: files
    hosts: files dns
  '';
in
pkgs.dockerTools.buildLayeredImage {
  name =
    if includeKvm then
      "localhost/nixos-config-openshell-agent-kvm"
    else
      "localhost/nixos-config-openshell-agent";
  tag = "latest";

  contents =
    agentPackages
    ++ [
      pkgs.nix
      pkgs.qemu_kvm
      pkgs.git
      pkgs.gh
      pkgs.spec-kit
      pkgs.zsh
      pkgs.tmux
      pkgs.neovim
      pkgs.just
      pkgs.bashInteractive
      pkgs.coreutils
      pkgs.gnutar
      pkgs.gzip
      pkgs.findutils
      pkgs.gnugrep
      pkgs.gnused
      pkgs.cacert
      pkgs.curl
      pkgs.jq
      pkgs.openssh
      pkgs.dockerTools.binSh
      pkgs.dockerTools.caCertificates
      policyFile
      nixConf
      passwdFile
      groupFile
      nsswitchFile
    ];

  fakeRootCommands = ''
    mkdir -p ./sandbox ./tmp ./nix/var/nix/profiles ./nix/var/nix/gcroots
    chown -R 1000:1000 ./sandbox ./nix/var
    chmod 1777 ./tmp
  '';

  config = {
    User = "1000:1000";
    WorkingDir = "/sandbox";
    Cmd = [ "/bin/bash" ];
    Env = [
      "HOME=/sandbox"
      "USER=sandbox"
      "PATH=/bin:/usr/bin:/nix/var/nix/profiles/default/bin"
      "SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt"
      "NIX_SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt"
      "TERM=xterm-256color"
    ];
  };
}
