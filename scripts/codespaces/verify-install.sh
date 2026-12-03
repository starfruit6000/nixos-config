#!/bin/bash
# Simulates GitHub Codespaces' dotfiles flow as the interactive user: clone the
# checkout to ~/dotfiles, run ./install.sh (twice, to prove idempotence) and
# require its "succeeded" result line, then check the installed tools from a
# fresh login shell.
set -euo pipefail

if [ "$(id -u)" = 0 ]; then
    printf '%s\n' 'Run as the interactive (non-root) user.' >&2
    exit 1
fi

source_root=$(CDPATH='' cd -P -- "$(dirname -- "$0")/../.." && pwd -P)
dotfiles=$HOME/dotfiles
rm -rf -- "$dotfiles"
cp -R -- "$source_root" "$dotfiles"

cd "$dotfiles"
log=$(mktemp)
trap 'rm -f -- "$log"' EXIT
for run in 1 2; do
    ./install.sh 2>&1 | tee "$log"
    grep -qF 'Dotfiles setup: succeeded' "$log" || {
        printf 'install.sh run %s did not report success.\n' "$run" >&2
        exit 1
    }
done
bash -l scripts/codespaces/check-tools.sh
# Only active in Codespaces; the devcontainer job sets CODESPACES=true.
if [ "${CODESPACES-}" = true ]; then
    [ "$(cat "${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/install-status")" = succeeded ] || {
        printf '%s\n' 'install-status was not set to succeeded.' >&2
        exit 1
    }
    grep -qF '>>> dotfiles install status >>>' "$HOME/.bashrc" || {
        printf '%s\n' 'The login notice was not added to ~/.bashrc.' >&2
        exit 1
    }
fi
printf '%s\n' 'Dotfiles install verified.'
