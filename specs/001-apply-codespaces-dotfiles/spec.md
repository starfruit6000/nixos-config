# Feature Specification: Apply personal dotfiles in GitHub Codespaces

**Feature Branch**: No dedicated branch; specified on `main`.

**Created**: 2026-11-21

**Status**: Draft

**Input**: “github codespaces need to work with my home-manager dotfiles. i want to be able to use a devcontainer from a different project and have my dotfiles applied to the codespace”

**Scope extension (2026-11-22)**: Use this repository's own default devcontainer to
launch OpenCode locally or in Codespaces and verify the same opt-in portable profile.

## Clarifications

### Session 2026-11-21

- Q: Which Home Manager settings should be available in another project's codespace? → A: All portable preferences for Zsh, tmux, Git, and Neovim; exclude credentials, workstation paths, and desktop settings.
- Q: If another project's codespace is missing one of the four tools, should personalization install it? → A: Yes. Supply missing tools for the interactive user so all four are ready to use, while preserving existing project tools and the default login shell.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Open another project's codespace with familiar settings (Priority: P1)

I select `nixos-config` once in my personal Codespaces dotfiles settings. When I open
another project's codespace, I get both that project's development tools and my own
terminal preferences, without asking the project maintainer to change anything.

**Why this priority**: Personalization is useful only if I can keep the project's devcontainer.

**Independent Test**: Create a fresh codespace in an unrelated project with its own
devcontainer. After setup finishes, open a terminal as the project's normal user, check
the preferences below, and run the project's documented development command.

**Acceptance Scenarios**:

1. **Given** I opted in and the project has no personal setup instructions, **when** setup
   finishes, **then** my Zsh `k` alias resolves to `kubectl`, tmux mouse support is on,
   Git uses my preferred default branch unless the repository overrides it, and Neovim's clipboard option matches my shared
   `unnamedplus` setting, without manual dotfile installation.
2. **Given** the project specifies a user and a development command, **when** I use the
   personalized environment, **then** that user can run the command as before and the
   project checkout has no changes from personalization.
3. **Given** I have not enabled personal dotfiles, **when** I create a codespace in the
   same project, **then** I get the project's normal setup without this repository's profile.
4. **Given** a supported devcontainer lacks one or more of the four tools, **when** setup
   finishes, **then** I can launch each missing tool as the project user with my settings
   active, without changing the project's existing tools or default login shell.

### User Story 2 - Carry a preference change into a fresh environment (Priority: P2)

I change a shared preference once in my Home Manager dotfiles and see it in my next
codespace without maintaining a separate copy for cloud use.

**Why this priority**: A second copy would drift from the preferences I use locally.

**Independent Test**: Publish alias A on the dotfiles default branch and create a codespace.
Publish alias B and rebuild the same codespace. Record the delivered commit, whether
setup reran, and the active alias. If the checkout remains at A, expect `different`
without changing it; if setup applied B, expect alias B once.

**Acceptance Scenarios**:

1. **Given** a published change to a portable preference, **when** a new codespace uses
   that revision, **then** its user sees the new value without a second preference edit.
2. **Given** an already personalized codespace, **when** its container is rebuilt using the
   latest published preferences, **then** those preferences are present once and unrelated user files survive
   wherever the platform preserves them.

### User Story 3 - Launch this repository's own workspace with OpenCode (Priority: P2)

I can open this repository with one default development environment on my
workstation or in GitHub Codespaces. The base workspace opens without setup.
When I opt into setup, the installer makes OpenCode and my shared preferences available.

**Why this priority**: The repository should provide a simple place to work on and
try its own dotfiles without weakening support for unrelated projects. This story
does not depend on rebuild freshness verification.

**Independent Test**: Open the default environment locally, run the installer,
then launch OpenCode and verify the shared preferences. Create two
fresh codespaces for this repository at the same revision, one with personal
dotfiles disabled and one with this repository selected and enabled; compare the
active preferences and confirm that the installer provides OpenCode only in
the opted-in run.

**Acceptance Scenarios**:

1. **Given** a supported local host without `/dev/kvm` or a host-only secret,
   **when** I open the default devcontainer, **then** I get a usable terminal
   without running setup. Running `./install.sh` explicitly makes OpenCode and
   the shared preferences available.
2. **Given** account-level personal dotfiles are enabled for this repository,
   **when** I create a fresh codespace on it, **then** OpenCode launches and the
   usual personal dotfiles setup applies the shared Zsh, tmux, Git, and Neovim
   preferences without an extra installation step or changes to the project checkout.
3. **Given** personal dotfiles are disabled, **when** I create a fresh codespace
   on the same revision, **then** the terminal opens normally and neither
   the profile nor OpenCode is installed by this repository.

### Edge Cases

- A project may choose a different username or home directory from the workstation.
  Personalization belongs to the interactive project user, never a hard-coded workstation user.
- If an unmanaged user file conflicts with a managed destination, preserve it and identify
  the conflicting path and how the user can resolve it before retrying.
- If required downloads are blocked, report incomplete personalization and provide retry
  instructions. The developer must still be able to open the project terminal.
- Missing workstation credentials, desktop services, or hardware must not prevent terminal
  preferences from applying in an otherwise supported codespace.
- Opening this repository as the project and selecting it as the personal dotfiles
  source must not apply the profile twice or modify the project checkout.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The user MUST be able to enable this repository once through personal Codespaces
  settings and receive its portable preferences automatically in new supported codespaces.
- **FR-002**: Personalization MUST use the project's chosen devcontainer and interactive user
  without edits to the project repository or replacement of its development tools.
- **FR-003**: The portable profile MUST use the workstation's Home Manager definitions for
  all portable preferences for Zsh, tmux, Git, and Neovim, subject to the exclusions in
  FR-004. Other tools' preferences are outside the initial scope.
- **FR-004**: Personalization MUST work without workstation secrets and MUST exclude private
  credentials, machine-specific paths, system policy, and desktop-only settings.
- **FR-005**: Reapplying the same profile MUST leave the same effective preferences, without
  duplicate entries or overwriting unrelated user files.
- **FR-006**: On conflict or unsupported setup, the user MUST be told what prevented completion
  and what to do next, while retaining access to the project terminal and conflicting files.
  For Zsh, tmux and Neovim, report incomplete setup if the project tool cannot use a
  shared setting; identify the tool and setting without replacing it. For Git, keep
  the executable on the project PATH and report whether its config was installed.
  Check effective Git settings with that executable after setup.
- **FR-007**: The user MUST have instructions for opting in, verifying the active preferences,
  and disabling personalization for future codespaces.
- **FR-008**: Personalization MUST supply any missing Zsh, tmux, Git, or Neovim for the
  interactive user without requiring manual installation or changing the default login shell.

- **FR-009**: After rebuild the developer MUST be able to check the personal dotfiles
  checkout against the live remote default branch using a shell command from any
  directory. Trigger it automatically where startup integration is safe. A mismatch
  or unavailable remote must not modify the checkout or delay terminal access.
- **FR-010**: This repository MUST provide one default devcontainer that uses
  an unmodified base image and opens locally and in GitHub Codespaces without
  `/dev/kvm` or a host-only secret. For this repository's workspace, `install.sh`
  MUST provide OpenCode if absent as part of opted-in setup.
- **FR-011**: In this repository's codespace, automatic application of the shared
  profile MUST use the existing account-level opt-in and `install.sh`. The
  devcontainer MUST NOT apply that profile through an unconditional lifecycle hook.
- **FR-012**: The repository MUST document how to launch the default environment
  locally, apply the portable profile explicitly with `./install.sh`, and verify it.

### Key Entities

- **Portable profile**: The subset of personal Home Manager preferences intended for both the
  workstation and cloud terminals.
- **Project devcontainer**: The environment chosen by the project's maintainers; it
  determines the project tools and the account receiving the portable profile.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: After one account-level opt-in, each portable preference for the four in-scope
  tools matches its shared value in fresh codespaces for two unrelated projects with
  distinct devcontainers, with zero manual installation steps per project. Git preferences
  are user-level defaults: the shared value applies outside a repository, and an explicit
  local override wins inside that repository. The alias,
  mouse, default branch, and clipboard checks in User Story 1 are examples.
- **SC-002**: In both projects, the developer completes the project's documented development
  command under its intended account, with zero project files changed by personalization.
- **SC-003**: A new codespace applies the published default-branch preferences without
  a second edit or manual installation. When setup reruns on rebuild it applies the
  revision Codespaces supplied, without duplicate preferences. Rebuild alone does
  not guarantee refresh; SC-007 covers detecting a retained revision.
- **SC-004**: In a conflicting-file trial and a blocked-download trial, the developer can open
  a terminal and identify the next recovery action from the setup result alone. The conflicting
  file retains its original contents.
- **SC-005**: Following the instructions alone, the developer can verify an enabled preference,
  opt out, and create a fresh environment that retains the project's original defaults.
- **SC-006**: In a fresh supported codespace initially missing at least one in-scope tool,
  the developer can launch all four after setup. Tools already supplied by the project
  retain their versions, and the user's default login shell is unchanged.

- **SC-007**: With published commit B and local A, report a mismatch; with clean B,
  report current; offline, report unknown. After successful setup with supported
  startup integration, the first interactive terminal initiates verification
  automatically. If setup did not rerun, use the manual check.
- **SC-008**: This repository passes three clean-environment smoke runs: one local
  launch and two fresh cloud launches at the same revision, with personalization off
  and on. The terminal starts in all three without host-only prerequisites.
  Setup adds neither OpenCode nor the shared profile before the local manual step
  or in the opted-out cloud run. After the manual step and in the opted-in run,
  OpenCode launches and the shared profile is active. Personalization
  leaves the project checkout unchanged. These runs do not replace SC-001 or SC-002.

## Assumptions

- The developer can enable GitHub Codespaces dotfiles and grant access to this repository.
- Configuration is supported in Linux Codespaces with a writable user home and all four
  compatible tools; once the dotfiles are available, no package lock or package download
  is needed in this case. Projects need not provide Home Manager.
- In v1, supplying a missing tool requires x86-64 GNU/Linux, a matching package lock,
  network access to its inputs, and permission to install user tools. Without a matching
  platform and lock, report incomplete setup with the missing tool and unsupported platform.
- The portable profile targets terminal work. Changing the project's default login shell,
  personalizing teammates' accounts, and live updates to running codespaces are outside scope.
- The local user already has a supported devcontainer runtime. Launching OpenCode
  is in scope; configuring credentials for optional model providers is not.
