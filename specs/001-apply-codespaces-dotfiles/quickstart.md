# Phase 1: Acceptance guide

Run after implementation and publication of the installer on the selected dotfiles
repository's default branch. Use a disposable fork for the preference-change trial.
You need Codespaces access to two unrelated projects with distinct Linux devcontainers
and a documented development command in each. Neither project needs this repository
as a dependency. See the [installer contract](contracts/install.md) for expected results.

1. **Record a baseline with dotfiles disabled.** In each project create a fresh codespace
   at a known commit. Record the output below and run the project's documented command.
   Choose at least one image missing an in-scope executable and one with existing tools.

   ```sh
   id -un
   getent passwd "$(id -un)" | cut -d: -f6,7
   for t in zsh tmux git nvim; do command -v "$t" || echo "$t missing"; done
   if command -v zsh >/dev/null; then zsh --version; fi
   if command -v tmux >/dev/null; then tmux -V; fi
   if command -v git >/dev/null; then git --version; git status --porcelain; fi
   if command -v nvim >/dev/null; then nvim --version | head -1; fi
   ```

2. **Opt in once.** At <https://github.com/settings/codespaces>, enable automatic dotfiles
   installation and select the personal repository. Create *new* codespaces from both
   baseline commits. Wait for setup and open a new terminal. Repeat step 1: previously
   present tools retain their paths and versions, formerly missing commands launch, and
   the user, shell, development command behavior, and checkout status match the baseline.

3. **Verify shared settings.** From a directory outside the project checkout run:

   ```sh
   zsh -ic 'alias k; umask; print -r -- "$EDITOR $VISUAL $SUDO_EDITOR"'
   tmux -L dotfiles-check new-session -d
   tmux -L dotfiles-check show-options -gv mouse
   tmux -L dotfiles-check kill-server
   git config --get init.defaultBranch
   git config --get pull.rebase
   nvim --headless '+lua print(vim.o.clipboard)' +qa
   ```

   Expect `kubectl`, `0002` (or `002`), `nvim` for all three editor values, `on`, `main`,
   `true`, and `unnamedplus`. Compare Git identity and the GitLab rewrite against the
   [portable inventory](data-model.md); no workstation safe directories or keys should
   have been installed. In a disposable repository set `git config --local init.defaultBranch trial`;
   expect `git config --get init.defaultBranch` there to return `trial`, and `main` outside it.

4. **Reapply and rebuild.** From the personal clone run `./install.sh` twice. Compare
   values, versions, and the occurrence count of managed includes after each run. In the
   disposable fork change one shared alias, publish it, and create a fresh codespace;
   confirm the new alias. Publish a different alias on that fork's default branch, then
   use **Codespaces: Rebuild Container** on the same codespace. Open a terminal and
   record the personal clone's `git rev-parse HEAD` from that clone, the setup-log
   evidence for whether the installer ran on this rebuild, and the effective alias.
   Do not fetch or rerun setup. If rerun is not observable, record it as unknown.
   A retained A is a delivery observation; B delivered and successfully applied
   with alias A still active is an activation failure.

5. **Exercise failure and recovery.** In a disposable, not-yet-personalized home with a
   clone, put an unmanaged file at the proposed Neovim entry point and record its
   `sha256sum`. Run `./install.sh`: expect nonzero status, the conflict path and remedy,
   identical checksum, and a usable terminal. Move the test file aside and retry. In a
   separate fresh case with a missing tool, block outbound package downloads; expect
   incomplete status and retry instructions. Restore connectivity and retry without
   editing the project. Check `creation.log` under `/workspaces/.codespaces/.persistedshare/`
   for platform-invoked runs.

   Also distinguish configuration from provisioning: with the checkout available and all
   four compatible tools present, block package downloads and expect successful setup.
   On a platform without a matching lock, remove one tool from the disposable image and
   expect incomplete status naming the missing command and platform. With a project non-Git tool
   that rejects a shared setting, expect incomplete status naming both, with its path
   and version unchanged. For interrupted setup, try a journal owned by a different user
   in a disposable home: expect refusal before any recovery writes.

6. **Opt out.** Disable dotfiles in account settings, create another fresh codespace,
   and compare against the baseline. Existing codespaces need not be reverted.

7. **Verify the workstation.** In the tracked implementation checkout, run
   `nixos-rebuild dry-run --flake .#t14gen3` before any switch; inspect changes to
   managed files and packages. On an approved activation verify the four applications'
   preferences plus workstation-only Git safe directories and existing host settings.

8. **Prove Git-free setup and retry.** In a disposable x86-64 GNU/Linux fixture,
   supply the source files at `/dotfiles` without `.git`, the other three compatible
   tools, `strace`, a writable non-root home and network access to the locked artifacts.
   Start in a separate read-only project directory, with no Git executable in the image.
   Run the following in one shell; inspect each trace before running any Git acceptance
   commands. A matching line (even an unsuccessful exec) or a nonzero installer exit fails.

   ```sh
   test ! -e /dotfiles/.git && ! command -v git || exit 1
   for pass in first retry; do
     trace=$(mktemp) || exit 1
     strace -f -s 4096 -e trace=execve,execveat -o "$trace" /dotfiles/install.sh || exit 1
     if grep -E '(execve\(|execveat\([^,]+, *)"([^"]*/)?git"' "$trace"; then exit 1; fi
   done
   ```

   Expect the same settings on both runs, one include and no reinstall.
   In a new project terminal run `command -v git`, `git --version` and the Git checks
   in step 3: the resolved executable should be the verified fallback. Repeat the trace
   with a working custom Git first on PATH and downloads blocked. Expect “Git config
   installed” without executing, replacing or downloading Git, even if the executable
   has no package record. In a new terminal confirm `command -v git` still resolves
   to that copy and use it for step 3, including the local override check. Record a
   wrong effective value as a post-install failure for that setting.

9. **Verify the source after rebuild.** Use the disposable fork from step 4. Begin
   with a clean personal clone at published default-branch commit A. In an unrelated
   project terminal run `dotfiles-check; echo "exit=$?"`: expect `current`, the fork's
   actual branch, A twice and exit 0. Publish B from another checkout. Before rebuilding
   run the command again: expect `different`, local A, remote B and exit 1. Verify
   that neither checkout's HEAD or files changed. Repeat with a default branch not
   named `main`.

   Rebuild without fetching or running the installer manually. After confirmed setup rerun with a supported
   startup include, open two interactive terminals. Both must be immediately usable.
   Read `cat "${XDG_STATE_HOME:-$HOME/.local/state}/codespaces-dotfiles/freshness"`
   after the background check finishes. Expect one observation for this setup,
   recording B as the remote tip. Compare its local tip to the personal clone and
   check the effective alias separately. A clean B plus alias B passes delivery;
   local A plus `different` correctly detects the retained clone. If setup did not
   rerun, invoke the script by absolute path from the personal clone and record its
   fresh result rather than counting an old status file as a startup observation.

   In the disposable clone at B, modify a tracked file: expect `different` despite
   equal commits. Deny remote access: expect `unknown` and exit 2 within ten seconds,
   with no credential prompt and a usable terminal. Restore access and retry manually.
   Invoke `scripts/codespaces/check-freshness.sh` by absolute path from an export
   without `.git`, while standing in a separate Git project: expect `unknown`, not
   that project's status. In a shell without safe startup integration, use the
   absolute path printed during setup and confirm the same manual results.

## US3 smoke runs: this repository's default workspace

These runs can precede US2 and do not replace the two unrelated-project trials.
For US3, use the actual [`starfruit6000/nixos-config`](https://github.com/starfruit6000/nixos-config)
repository, not a fork. Push the stock-image devcontainer and updated `install.sh`
to its default branch before testing. Open both Codespaces from that repository,
and select that same repository as the account dotfiles source for the opted-in run.
Use a clean local home inside the container and two fresh Codespaces at the same
published project revision. Disable any local Dev Containers client dotfiles
automation for this trial, and do not reuse a home or volume with previously
applied dotfiles. In the opted-in run, record the personal source revision
separately from the project revision.
Do not expose `/dev/kvm`, pass host-only secrets, or configure a model provider for
these checks. Before and after personalization, compare `git status --porcelain`
in the **project** checkout, not the personal source clone.

| Run | Action | Expected |
|---|---|---|
| Local | Open the repository with the client's default configuration. Record the baseline, run `./install.sh` from the project checkout, and open a fresh terminal. Run `opencode --version` and `opencode`; exit after the TUI opens. | Before the manual step only the base environment is present. After it, OpenCode opens without credentials and step 3 matches the shared values. |
| Codespaces, opted out | At [Codespaces settings](https://github.com/settings/codespaces), disable automatic dotfiles installation. Create a fresh codespace on this repository. Check the terminal, `command -v opencode` and which profile tools are on PATH. | A usable base terminal; no repository-installed OpenCode, profile files, includes, or fallback tools. |
| Codespaces, opted in | Enable automatic installation and select this repository. Create another new codespace at the same revision. Run `opencode --version`, launch `opencode`, and run step 3 in a fresh terminal. Do not invoke `install.sh` manually. | OpenCode opens, the four shared preferences match, and the managed includes occur once. The project checkout status matches the opted-out baseline. |

Use a supported x86-64 GNU/Linux environment with download access when a tool
is missing. Compare against the baseline: after setup all four tools launch, and
pre-existing commands keep their paths and versions.

Record the revision, launch and tool observations, profile presence before and after
the local manual step, and checkout status in the US3 smoke evidence. Compare
managed includes as well as effective values: a base image default can coincidentally
match a personal preference without personalization having run.
