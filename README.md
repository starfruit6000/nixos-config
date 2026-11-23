# nixos-config

## Testing the NixOS configuration in a VM

From the repository root on a NixOS machine, run:

```sh
nix run .#vm
```

(or `just vm`, which stages untracked files before launching).

This builds and boots the portable NixOS configuration (`configuration.nix`,
`home.nix`, and `dotfiles/portable/home-manager.nix`) with `hosts/vm.nix` in
QEMU without requiring `t14gen3` hardware or host-only `sops` keys.

- **Login:** user `gorgonzola5000`, password `test` (passwordless `sudo` in the VM).
- **SSH:** `ssh -p 2222 gorgonzola5000@localhost`
- **Disk:** uses a temporary disk image by default and cleans it up on exit. Set
  `NIX_DISK_IMAGE=./vm.qcow2 nix run .#vm` to keep state across restarts.

## Running the agent harness in a sandbox

### Setting up MCP connections

This only needs to be done once
```sh
bash -c '
  read -r -s -p "GitHub PAT: " github_pat || exit 1
  printf "\n"
  [ -n "$github_pat" ] || exit 1
  printf "%s" "$github_pat" | podman secret create codex-github-pat -
'
```

### Running the separate Podman sandbox

The harness is isolated with Podman directly. From the repository root:

```sh
podman build -t agent-sandbox .
podman run --rm -it \
  --userns=keep-id:uid=1000,gid=1000 \
  --volume "$PWD:/workspace:ro" \
  --secret codex-github-pat,type=env,target=CODEX_GITHUB_PAT \
  agent-sandbox
```

The repository is mounted read-only at `/workspace`, and the container runs as uid/gid 1000.
## Default devcontainer: local and GitHub Codespaces

The default devcontainer only selects a stock image. It does not install
OpenCode or apply dotfiles at build or startup. No host device or secret is
needed to open the terminal.

- **Locally:** Open this checkout using your Dev Containers client. In the
  container terminal, run `./install.sh` from the repository root and open a new
  terminal. Launch `opencode`.
- **In Codespaces:** Select `starfruit6000/nixos-config` as your personal dotfiles
  repository, then create a fresh Codespace on `starfruit6000/nixos-config`.
  Wait for account-level setup and launch `opencode` in a new terminal. Do not
  run the installer manually for the [smoke test](specs/001-apply-codespaces-dotfiles/quickstart.md#us3-smoke-runs-this-repositorys-default-workspace).
  With dotfiles disabled, the same devcontainer opens a base terminal without
  installing OpenCode or applying this profile.

Home Manager installs OpenCode as part of the same portable profile in this
workspace and in any other Codespace using these dotfiles. Provider
authentication is separate and is not needed to open its interface.

### Use Google AI Pro in a project

The shared Home Manager profile also installs Google's Antigravity CLI. Run
`agy` in your project and follow the sign-in prompts using the Google account
with the AI Pro subscription. Sign in separately in each environment as needed;
credentials are not part of the dotfiles. This does not connect Google AI Pro
to OpenCode or enable Gemini API billing.

## Personal dotfiles in GitHub Codespaces

In [your Codespaces settings](https://github.com/settings/codespaces), enable
**Automatically install dotfiles** and select this repository. Open a new
codespace in your project; no change to its devcontainer is needed.

Setup uses the interactive user's home. `install.sh` just bootstraps Nix if
needed and activates Home Manager. The workstation and Codespaces share
`dotfiles/portable/home-manager.nix` for OpenCode, Antigravity CLI (`agy`),
Codex, GitHub Copilot CLI (`copilot`), GitHub CLI (`gh`), Spec Kit (`specify`),
Zsh, tmux, Git, and Neovim; workstation-only settings are not activated in the
container. The portable profile needs network access for its first build. If Nix
is absent, the standard Linux bootstrap needs permission to initialize `/nix`.

In a new terminal, check `zsh -ic 'alias k; umask'`, Git with
`git config --get init.defaultBranch` outside the project, and Neovim with
`nvim --headless '+lua print(vim.o.clipboard)' +qa`. Inside a tmux session,
`tmux show-options -gv mouse` should print `on`. A repository's local Git
settings take precedence. Check effective values in a fresh terminal.

Home Manager backs up conflicting files to `*.before-home-manager`; inspect
these before migrating settings and resolve any backup collision before retrying. If
downloads were blocked, restore access and retry using the absolute `install.sh`
path in the diagnostic. The Codespaces setup log is normally at
`/workspaces/.codespaces/.persistedshare/creation.log`. Disable automatic
dotfiles installation in account settings to opt out for future codespaces.
