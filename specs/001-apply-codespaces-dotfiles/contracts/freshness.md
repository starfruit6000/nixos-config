# Freshness check: `dotfiles-check`

**Caller:** Run `dotfiles-check` from any directory for a new synchronous observation.
The installer exposes a user-owned launcher bound to the personal source directory
discovered at setup. The executable `scripts/codespaces/check-freshness.sh` can also
be invoked by absolute path directly from that clone. Do not overwrite a conflicting
command; report the absolute-path fallback.

**Subject:** Require the bound source directory to be the Git worktree root; do not
discover an enclosing repository or inherit project `GIT_DIR`, `GIT_WORK_TREE`, index
or other repository overrides. Read its `HEAD` commit. Query its `origin` using
`git ls-remote --symref origin HEAD`; require a `refs/heads/…` symbolic target and
the full advertised HEAD object ID from the same successful response. Do not assume
`main`, compare cached refs, or infer ancestry. Inspect tracked changes and
nonignored untracked files with optional Git index writes disabled.

| First output word | Exit | Meaning at observation time |
|---|---:|---|
| `current` | 0 | Clean checkout; identical commits. |
| `different` | 1 | Both tips known; commits differ or local files are modified. Indicate which. |
| `unknown` | 2 | Missing Git, metadata, remote, unreadable worktree, malformed advertisement, denied access, offline or timeout. |

Print one line with timestamp, branch and both full commits when known. On mismatch
recommend inspecting the personal clone and preserving local edits; for unknown
report the reason and how to retry. Never print raw remote diagnostics or credential
URLs. Use existing noninteractive access; bound the probe including transport and
helpers to ten seconds. If the deadline cannot be enforced, report unknown.
Do not fetch, pull, reset, provision packages, change refs, or run the installer.

**Startup:** Successful Codespaces setup registers the launcher and, where safe, one
managed interactive Bash or Zsh startup include. Arm a pending check even after a
verified no-op installation. Registration never executes Git. The first interactive
Codespaces shell atomically claims the pending generation and dispatches the check
with terminal I/O detached. Concurrent terminals must not duplicate it. Publish its
timestamped result atomically at `${XDG_STATE_HOME:-$HOME/.local/state}/codespaces-dotfiles/freshness`;
tell the user where to read it without waiting. Invalidate old results when rearming
and discard late results from older generations. If the include cannot safely be
installed, report the manual invocation and leave startup alone. Offline checks
must not fail setup or login. Ordinary resume without reinstallation does not rearm
the check; the manual command always queries afresh.
