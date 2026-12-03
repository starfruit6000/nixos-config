#!/bin/bash
# Hermetic test of install-status.sh: a temporary HOME, plain files standing in
# for terminals, and real interactive shells to read the login notice.
set -euo pipefail

root=$(CDPATH='' cd -P -- "$(dirname -- "$0")/../.." && pwd -P)
work=$(mktemp -d)
trap 'kill "${live:-}" 2>/dev/null || :; rm -rf -- "$work"' EXIT
export HOME=$work/home
mkdir -p "$HOME" "$work/pts"
unset XDG_STATE_HOME
state=$HOME/.local/state/dotfiles/install-status

fail() { printf 'install-status test: %s\n' "$*" >&2; exit 1; }

# Runs a status function the way install.sh does: in POSIX sh, in a Codespace.
run() {
    CODESPACES=true install_status_ptys=$work/pts \
        sh -c '. "$1"; shift; "$@"' sh "$root/scripts/codespaces/install-status.sh" "$@"
}
# Output of a new interactive shell.
login() { bash -ic true 2>&1 || :; }
expect_login() {
    login | grep -qF "$1" || fail "new shell should say: $1"
}
expect_silent_login() {
    ! login | grep -qiE 'dotfiles install' || fail 'new shell should be silent'
}

: > "$HOME/.bashrc"
: > "$work/pts/1"

run install_status_begin
run install_status_begin
[ "$(grep -c '>>> dotfiles install status >>>' "$HOME/.bashrc")" -eq 1 ] || fail 'notice must be added once'
read -r word pid < "$state"
[ "$word" = running ] || fail "expected running, got: $word"

# A dead PID must not be reported as running forever.
printf 'running 999999\n' > "$state"
expect_login 'did not succeed'

# A live install.sh is reported as running. It blocks in the shell builtin
# `read` so there is no child process to leave behind holding our output open.
mkfifo "$work/fifo"
printf '#!/bin/sh\nread -r _ < "%s"\n' "$work/fifo" > "$work/install.sh"
chmod +x "$work/install.sh"
"$work/install.sh" > /dev/null 2>&1 < /dev/null & live=$!
printf 'running %s\n' "$live" > "$state"
expect_login 'still running'

run install_status_end failed
[ "$(cat "$state")" = failed ] || fail 'expected failed'
expect_login 'did not succeed'

run install_status_end succeeded
[ "$(cat "$state")" = succeeded ] || fail 'expected succeeded'
expect_silent_login
for _ in 1 2 3 4 5 6 7 8 9 10; do
    grep -qF 'Dotfiles install finished' "$work/pts/1" && break
    sleep 0.5
done
grep -qF 'Dotfiles install finished' "$work/pts/1" || fail 'open terminals were not notified'

# Home Manager replaces ~/.bashrc with a read-only symlink: leave it alone and
# still record the state.
rm -f "$state" "$HOME/.bashrc"
: > "$work/managed"
chmod 444 "$work/managed"
ln -s "$work/managed" "$HOME/.bashrc"
run install_status_begin || fail 'begin must not fail on a symlinked ~/.bashrc'
[ ! -s "$work/managed" ] || fail 'a symlinked ~/.bashrc was modified'
read -r word _ < "$state"
[ "$word" = running ] || fail 'state must be recorded without a writable ~/.bashrc'

# Outside Codespaces nothing happens (skipped where the Codespaces dir exists).
if [ ! -d /workspaces/.codespaces ]; then
    rm -rf "$HOME/.local"
    env -u CODESPACES sh -c '. "$1"; install_status_begin; install_status_end succeeded' sh \
        "$root/scripts/codespaces/install-status.sh"
    [ ! -e "$HOME/.local" ] || fail 'must do nothing outside Codespaces'
fi

printf '%s\n' 'install-status test passed.'
