{ lib }:

includeKvm:
let
  rwPaths = [
    "/sandbox"
    "/tmp"
    "/nix/var"
    "/dev/null"
    "/dev/pts"
    "/dev/tty"
  ] ++ lib.optional includeKvm "/dev/kvm";
  rwYaml = lib.concatMapStringsSep "\n" (p: "    - ${p}") rwPaths;
in
''
  version: 1
  filesystem_policy:
    include_workdir: true
    read_only:
      - /bin
      - /etc
      - /lib
      - /lib64
      - /nix/store
      - /proc
      - /usr
      - /dev/urandom
      - /dev/zero
    read_write:
  ${rwYaml}
  landlock:
    compatibility: hard_requirement
  process:
    run_as_user: "sandbox"
    run_as_group: "sandbox"
  network_policies:
    github:
      endpoints:
        - host: github.com
          port: 443
        - host: api.github.com
          port: 443
        - host: api.githubcopilot.com
          port: 443
        - host: objects.githubusercontent.com
          port: 443
        - host: raw.githubusercontent.com
          port: 443
        - host: codeload.github.com
          port: 443
      binaries:
        - path: /nix/store/*/bin/*
        - path: /nix/store/*/libexec/git-core/*
        - path: /bin/*
    nix_caches:
      endpoints:
        - host: cache.nixos.org
          port: 443
        - host: channels.nixos.org
          port: 443
        - host: releases.nixos.org
          port: 443
      binaries:
        - path: /nix/store/*/bin/*
        - path: /nix/store/*/libexec/git-core/*
        - path: /bin/*
    model_providers:
      endpoints:
        - host: api.openai.com
          port: 443
        - host: chatgpt.com
          port: 443
        - host: api.anthropic.com
          port: 443
        - host: generativelanguage.googleapis.com
          port: 443
        - host: oauth2.googleapis.com
          port: 443
        - host: www.googleapis.com
          port: 443
        - host: cloudcode-pa.googleapis.com
          port: 443
        - host: daily-cloudcode-pa.googleapis.com
          port: 443
        - host: aicode.googleapis.com
          port: 443
        - host: accounts.google.com
          port: 443
        - host: openrouter.ai
          port: 443
      binaries:
        - path: /nix/store/*/bin/*
        - path: /nix/store/*/libexec/git-core/*
        - path: /bin/*
''
