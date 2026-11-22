# Phase 0: Codespaces integration decisions

### Who starts personalization?

**Decision:** Ship an executable root `install.sh` in the personal dotfiles repository.
Resolve its inputs relative to the script, not the current project. Use the actual
interactive account and home; never assume the workstation username.

**Rationale:** [Codespaces personalization](https://docs.github.com/en/codespaces/setting-your-user-preferences/personalizing-github-codespaces-for-your-account#dotfiles)
recognizes this entry point after account opt-in. A new codespace picks up published
dotfiles changes; test a rebuild after publishing another change. The project owner
need not add a feature, lifecycle command, or base image.

**Alternatives considered:** GitHub's default top-level symlinks cannot install missing
tools or select a portable subset. Changing the target devcontainer defeats cross-project reuse.

### Which dotfiles does setup apply?

Apply the files beside `install.sh` on every invocation. Inside the installer there is no revision lookup,
saved version or hash of the dotfiles. GitHub documents fresh clones for new codespaces;
use the changed-alias rebuild trial to verify whether rebuild also refreshes the clone.

**Git defaults:** Use a native user-scope include for the shared fragment. Preserve
existing config and credential helpers; check the selected config path, managed include
and fragment bytes directly. Respect redirected global config or report a path conflict.
Probe the other tools normally. For Git, keep the executable found on PATH; only
provision a locked fallback when Git is missing. Checking the config files at setup
and the effective values afterwards works for both packaged and custom Git binaries.

### How can the rebuilt codespace verify its dotfiles?

**Decision:** Ship a separate user-invocable POSIX shell script. Bind it to the
personal clone, compare its clean worktree and local commit with the default branch
and tip advertised by `origin` in one [Git ls-remote](https://git-scm.com/docs/git-ls-remote)
query. Use exact object equality, not history traversal. No package installation or
revision comparison is added to `install.sh`.

**Rationale:** The [personal dotfiles documentation](https://docs.github.com/en/codespaces/setting-your-user-preferences/personalizing-github-codespaces-for-your-account#dotfiles)
describes a setup entry point and new codespaces receiving changes, not an account-level
hook guaranteed to run on every resume. The [rebuild guide](https://docs.github.com/en/codespaces/developing-in-a-codespace/rebuilding-the-container-in-a-codespace#persisting-data-over-a-rebuild)
distinguishes persisted workspace files from a recreated container home. Use the first
supported interactive shell after setup as the personal startup opportunity; make a
manual absolute-path invocation available even when only the clone survives.
Use an early rebuild trial to observe clone refresh and installer rerun separately.
A retained clone is a platform observation; reporting it as current is a verifier
failure. Applying a different alias than the supplied revision is an activation failure.

**Alternatives considered:** A project `postStartCommand` could run before any shell,
but needs consuming-project cooperation. Calling Git within installation breaks offline
and metadata-free setup; calling it synchronously in every shell delays login.
Cached `origin/HEAD` can miss a default-branch rename; `git pull` changes files and
can conflict with local changes. Neither is suitable for a read-only observation.

### What is shared with Home Manager?

**Decision:** Extract portable preferences into native configuration fragments under
`dotfiles/portable/`. The workstation Home Manager module consumes those sources
(e.g. Git include, Zsh init content, tmux extra config, Neovim init Lua). Codespaces
installs the same sources in user configuration locations without evaluating `home.nix`.
Represent editor defaults once as shared values consumed by both environments.

**Rationale:** `home.nix` mixes Git identity, branch, rebase, and URL rewriting with
workstation-only safe directories; editor preferences sit alongside SSH, SOPS, Kubernetes,
and desktop settings. An allowlist preserves the portable behavior without evaluating or
copying host policy. Native config is also read by project-provided binaries.

**Alternatives considered:** Standalone Home Manager in every codespace would need a
working Nix runtime and store even when all four binaries already exist. At the locked
Home Manager revision, the [tmux module](https://github.com/nix-community/home-manager/blob/2b13c9cb3aa20653e6f8ee0b7f8331a53ea9b0a9/modules/programs/tmux.nix)
supports configuration without installing tmux, whereas the
[Neovim module](https://github.com/nix-community/home-manager/blob/2b13c9cb3aa20653e6f8ee0b7f8331a53ea9b0a9/modules/programs/neovim/default.nix)
normally configures a wrapped editor. Shared native settings avoid requiring that wrapper
in a project with its own editor. Importing the
whole workstation module would deploy unrelated packages and machine settings. Maintaining
parallel definitions would make a one-edit preference update impossible.

### How are missing tools supplied without replacing project binaries?

**Decision:** Probe the project's effective commands first. For missing tools only, use
a pinned, checksum-verified user-local micromamba and reviewed per-tool explicit package
locks for the native Linux architecture. Install into private prefixes and expose only
the missing executable names, not their dependency directories, on the user's PATH.
Recheck paths in a fresh terminal. When a later image supplies a tool, retire only the
installer's fallback for that name.

**Rationale:** [Micromamba](https://mamba.readthedocs.io/en/latest/user_guide/micromamba.html)
can install into a user-owned prefix without shell activation or a system service.
Separate prefixes keep a fallback's dependencies from changing the project's compiler,
shell, or Git. Check binary availability and runtime dependencies on clean test images
before publishing the locks. Include bootstrap and transitive artifact checksums in review.

**Alternatives considered:** Installing via a system package manager requires privileges
and can upgrade project packages. Putting a complete personal tool environment first on
PATH can silently shadow tools. Merely copying preferences fails the missing-tool scenario.

### How should this repository launch its own workspace?

**Decision:** Use one regular default descriptor pointing to an unmodified
non-root base image whose built-in utilities satisfy `install.sh`. Do not
build an image or install anything through the descriptor. Move pinned OpenCode
`2.3.2` provisioning into `install.sh` for this repository's workspace only.
Keep the existing four-tool scope for unrelated projects.
Do not carry over Nix, Spec Kit, Codex, Copilot, SSH, Kubernetes features, VM
devices, Podman secrets, or credential-dependent setup into the default.

**Rationale:** [Codespaces devcontainers](https://docs.github.com/en/codespaces/setting-up-your-project-for-codespaces/adding-a-dev-container-configuration/introduction-to-dev-containers)
and [local Dev Container clients](https://code.visualstudio.com/docs/devcontainers/containers#_quick-start-open-an-existing-folder-in-a-container)
can consume the same checked-in definition. Nested definitions are selectable
alternatives, not layers of the default profile.
[Personal dotfiles](https://docs.github.com/en/codespaces/setting-your-user-preferences/personalizing-github-codespaces-for-your-account#dotfiles)
already supply a distinct opt-in and installer entry point. Using it here exercises
the same tool selection and provisioning as in other projects. Don't remove tools
already present or needed independently by the workspace. The [OpenCode CLI guide](https://opencode.ai/docs/cli)
documents launching the TUI with `opencode`; a version print by itself is not a
launch test, and a model request adds unrelated provider requirements.

**Alternatives considered:** Keeping local and cloud profiles would duplicate the
build and permit drift. Baking in preferences or using `postCreateCommand` for
unconditional personalization would make opted-out workspaces indistinguishable
from opted-in ones and could run the installer twice. Requiring VM tooling or a
NixOS build to start OpenCode would couple this workspace to the host.

### What happens when setup cannot complete?

**Decision:** Preflight paths, permissions, non-Git tool compatibility, and ownership before
publishing changes. Use platform-native include/drop-in locations where available; never
force an unmanaged destination. Stage downloads outside the project, verify them before
use, and distinguish complete from incomplete setup. Retrying runs the same entry point.

**Rationale:** The [troubleshooting guide](https://docs.github.com/en/codespaces/troubleshooting/troubleshooting-personalization-for-codespaces#troubleshooting-dotfiles)
identifies the personal clone and creation logs. Keep output useful there; never install a
login-time dependency on the network. [Rebuild behavior](https://docs.github.com/en/codespaces/developing-in-a-codespace/rebuilding-the-container-in-a-codespace#persisting-data-over-a-rebuild)
means `$HOME` is not a persistence guarantee: derive state from the selected revision.

**Alternatives considered:** Overwrite-and-back-up changes which file the project reads;
silent skipping makes an incomplete profile indistinguishable from a working one.
