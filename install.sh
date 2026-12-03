#!/bin/sh
set -eu

# Last line of output, for humans and CI (the Codespaces setup log).
portable_source=
status_started=
report_result() {
    status=$?
    trap - EXIT
    [ -z "$portable_source" ] || rm -rf -- "$portable_source"
    if [ "$status" -eq 0 ]; then
        printf '%s\n' 'Dotfiles setup: succeeded'
        [ -z "$status_started" ] || install_status_end succeeded || :
    else
        printf '%s\n' "Dotfiles setup: failed (exit $status)" >&2
        [ -z "$status_started" ] || install_status_end failed || :
    fi
    exit "$status"
}
trap report_result EXIT
trap 'exit 1' HUP INT TERM

case $0 in
    */*) entry=$0 ;;
    *) entry=$(command -v "$0") || exit 1 ;;
esac
case $entry in /*) ;; *) entry=./$entry ;; esac
source_root=$(CDPATH='' cd -P -- "${entry%/*}" && pwd -P) || exit 1

if [ "$#" -ne 0 ]; then
    printf '%s\n' 'Usage: install.sh (no arguments)' >&2
    exit 1
fi

. "$source_root/scripts/codespaces/nix-bootstrap.sh"
if [ "$(id -u)" = 0 ]; then
    printf '%s\n' 'Run this installer as the interactive user, not root.' >&2
    exit 1
fi
case ${HOME-} in
    /*) [ -d "$HOME" ] && [ -w "$HOME" ] &&
        [ "$(stat -c %u -- "$HOME")" = "$(id -u)" ] || bootstrap_error 'Use your own writable home.';;
    *) bootstrap_error 'HOME must be an absolute path.';;
esac
. "$source_root/scripts/codespaces/install-status.sh"
install_status_begin && status_started=1 || :
ensure_nix
export DOTFILES_HOME_USER="$(id -un)" DOTFILES_HOME_PATH="$HOME"
# Home Manager's activation script reads $USER, which non-login callers may not set.
export USER=${USER:-$DOTFILES_HOME_USER}
# Only send the portable module and pinned inputs to Nix, not the checkout's
# metadata, workstation configuration, or any local credentials.
portable_source=$(mktemp -d) || bootstrap_error 'Could not create a temporary flake source.'
mkdir -p "$portable_source/dotfiles"
cp -- "$source_root/flake.nix" "$source_root/flake.lock" "$portable_source/"
cp -R -- "$source_root/dotfiles/portable" "$source_root/dotfiles/agents" "$portable_source/dotfiles/"
generation=$(nix --extra-experimental-features 'nix-command flakes' build \
    --impure --no-write-lock-file --no-link --print-out-paths \
    "path:$portable_source#homeConfigurations.portable.activationPackage") ||
    bootstrap_error 'Home Manager could not build the portable profile.'

# Preserve existing unmanaged startup/config files beside their old paths.
# Home Manager refuses activation if a backup would overwrite an existing one.
export HOME_MANAGER_BACKUP_EXT=before-home-manager
unset HOME_MANAGER_BACKUP_OVERWRITE HOME_MANAGER_BACKUP_COMMAND
"$generation/activate" ||
    bootstrap_error 'Home Manager could not activate the portable profile. Inspect any reported conflicts and retry.'
