# Phase 1: Portable profile model

| Entity | Identity and fields | Relationships and validation |
|---|---|---|
| Portable profile | tool name; source fragment; intended setting | Read the shared files alongside the installer. Allowed tools: `zsh`, `tmux`, `git`, `nvim`. Each shared value has exactly one source. |
| Activation target | Current user ID, home, config directories, original PATH, native platform | Discover at invocation. Destinations must belong to this user's environment, never the project checkout or another account. |
| Tool selection | Command name, project executable, otherwise matching fallback lock | Select once per run from project PATH excluding previously managed fallbacks. A project executable always wins. For an existing Git only its path is needed. |
| Managed destination | Path, source identity, installation type, previous managed fingerprint | One owner per destination. Reuse an unchanged managed entry; protect unrelated files and locally changed entries. Never follow an unexpected destination symlink for writing. |
| Activation result | status, affected paths, remedy if incomplete | Report whether the dotfiles were applied. Logs contain no environment or credential dumps. |

## Post-install verification

| Entity | Identity and fields | Relationships and validation |
|---|---|---|
| Freshness observation | source root, local commit, remote branch, remote commit, worktree state, observed time, outcome | Bound to the personal checkout. Derive `current`, `different` or `unknown` per [CLI contract](contracts/freshness.md); missing evidence never proves freshness. Independent of activation success. |
| Startup check request | activation generation, pending state, result path | Rearm after successful setup. First eligible interactive shell claims the generation once. Only its observation may replace this generation's pending status. |

## Repository workspace (US3)

| Entity | Identity and fields | Relationships and validation |
|---|---|---|
| Project devcontainer | profile path, tool inventory, runtime prerequisites | This repository has one default profile referencing an unmodified base image. Startup must not require a host device or a host-only secret. Tool provisioning belongs to the installer, including OpenCode for this repository's opted-in workspace. |
| Workspace launch | environment, personalization mode, project revision | Environment is local or Codespaces. Local mode is unapplied until explicit installation; Codespaces mode follows the account setting. Compare the two cloud modes at the same project revision. The project checkout and the personalization source are distinct roles even when both come from this repository. |

## Portable inventory

- **Zsh:** `k` alias and startup umask. The alias does not imply installing `kubectl`.
- **tmux:** Mouse support.
- **Git:** Identity, default branch, pull policy, and GitLab URL rewrite. Keep the
  workstation's absolute `safe.directory` entries local to `home.nix`. Do not install
  a key or promise remote authentication. Preserve project-local Git overrides.
- **Neovim:** Clipboard option and editor defaults (`EDITOR`, `VISUAL`, `SUDO_EDITOR`).
  Test the setting, not access to a desktop clipboard service.

## Activation lifecycle

Opted out → no personal installation. Opted in → validate user, home, and journal ownership
→ recover interrupted state if present → discover current project commands → preflight
destinations → stage verified inputs → activate config and fallbacks →
verify → complete. A conflict or unsupported input produces an incomplete result; retry
after resolving the reported cause. Roll back changes from a failed publish, keeping the
last working configuration. A rebuilt home starts discovery again; a fresh codespace
uses the revision provided by GitHub. Opting out affects future codespaces.
