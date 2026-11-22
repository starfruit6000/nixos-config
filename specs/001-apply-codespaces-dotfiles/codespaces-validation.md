# Codespaces validation

## Local fixture results

- An isolated x86-64 GNU/Linux home with all four tools absent from its PATH
  installed the pinned fallbacks. The installed tools launched: Zsh 5.9.2,
  tmux 3.8, Git 2.56.1, and Neovim 0.12.6. First-run and successful retry
  traces contained no Git execution.
- A source export without `.git`, a read-only working directory, and a custom
  unregistered Git first on PATH passed setup and retry without `curl` available.
  Neither trace contained a Git execution. In a separate post-install check
  that Git reported `main` outside a repository and `trial` with an explicit
  repository-local override. The preexisting Bash startup comment survived
  and there was exactly one managed shell block.
- A preexisting unmanaged Neovim init caused nonzero exit with its path and
  an absolute retry command; its checksum was unchanged and Git config was
  not created.
- With Neovim and the download utility absent, provisioning reported the bootstrap
  failure and did not publish Git config. A separate fixture left a published but
  uncommitted valid journal; installer retry restored the fixture's original file
  and applied the full profile.
- POSIX shell syntax checks and `nix-instantiate --parse home.nix` passed.
  Parsing is not a workstation dry run.

## Pending

- The opted-in and opted-out comparison in two unrelated live GitHub Codespaces,
  including project development commands and checkout baselines.
- Remaining quickstart checks, including a network-blocked provisioning trial and
  the workstation rebuild dry run. No workstation configuration was activated.
