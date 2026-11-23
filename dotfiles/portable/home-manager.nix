{ lib, pkgs, ... }:

let
  editor = lib.removeSuffix "\n" (builtins.readFile ./editor-defaults);
in
{
  home.packages = [
    pkgs.opencode
    pkgs.antigravity-cli
    pkgs.codex
    pkgs.github-copilot-cli
    pkgs.gh
    pkgs.spec-kit
  ];
  home.sessionVariables = {
    EDITOR = editor;
    VISUAL = editor;
    SUDO_EDITOR = editor;
  };

  programs.zsh = {
    enable = true;
    initContent = builtins.readFile ./zsh.zsh;
  };
  programs.tmux = {
    enable = true;
    extraConfig = builtins.readFile ./tmux.conf;
  };
  programs.git = {
    enable = true;
    includes = [{ path = "${./gitconfig}"; }];
  };
  programs.neovim = {
    enable = true;
    initLua = builtins.readFile ./init.lua;
  };
}
