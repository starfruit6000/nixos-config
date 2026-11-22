# Sourced by install.sh.
init_context() {
    activation_uid=$(id -u) || incomplete preflight user 'Cannot determine the interactive user'
    [ "$activation_uid" != 0 ] ||
        incomplete preflight user 'Run as the interactive project user, not root'
    activation_path=${PATH-}
    platform="$(uname -s)/$(uname -m)"
    if [ "$platform" = Linux/x86_64 ] && getconf GNU_LIBC_VERSION >/dev/null 2>&1; then
        lock_platform=linux-64
    else
        lock_platform=
    fi
    case ${HOME-} in /*) ;; *) incomplete preflight HOME 'Set HOME to the absolute user home';; esac
    activation_home=$(realpath -ms -- "$HOME") ||
        incomplete preflight HOME 'Set HOME to the interactive user home'
    if [ "$activation_home" = / ] || [ "$(realpath -e -- "$HOME")" != "$activation_home" ] ||
        [ "$(stat -c %u -- "$activation_home")" != "$activation_uid" ] ||
        [ ! -d "$activation_home" ] || [ ! -w "$activation_home" ]; then
        incomplete preflight HOME 'Use an owned writable home without symlink components'
    fi
    config_dir=${XDG_CONFIG_HOME:-$activation_home/.config}
    state_dir=${XDG_STATE_HOME:-$activation_home/.local/state}/codespaces-dotfiles
    work_dir=$(pwd -P)
    project_root=
    if [ -n "${CODESPACE_VSCODE_FOLDER-}" ] && [ -d "$CODESPACE_VSCODE_FOLDER" ]; then
        project_root=$(realpath -e -- "$CODESPACE_VSCODE_FOLDER")
    fi
    checkout_root=
    scan=$work_dir
    while [ "$scan" != / ]; do
        if [ -e "$scan/.git" ] && [ "$scan" != "$source_root" ]; then
            checkout_root=$scan
            break
        fi
        scan=${scan%/*}
        scan=${scan:-/}
    done
    safe_target "$state_dir" ||
        incomplete preflight "$state_dir" 'Use a state directory within the user home and outside the project'
    safe_target "$config_dir" ||
        incomplete preflight "$config_dir" 'Use a config directory within the user home and outside the project'
}

# The hosted workspace and personal dotfiles clone are separate inputs.
# Locally, use the documented manual invocation from the project root.
repository_workspace() {
    case ${CODESPACES-} in
        true) [ "${GITHUB_REPOSITORY-}" = starfruit6000/nixos-config ];;
        ''|false)
            [ "$work_dir" = "$source_root" ] &&
                [ -n "${source_root-}" ] &&
                [ -f "$source_root/.devcontainer/devcontainer.json" ] &&
                [ ! -L "$source_root/.devcontainer/devcontainer.json" ]
            ;;
        *) return 1;;
    esac
}

# The caller may opt in to inspecting/replacing an existing final symlink. Parent
# directories must always be owned real directories; link targets are never written.
safe_target() (
    target=$1
    case $target in "$activation_home"/*) ;; *) exit 1;; esac
    [ "$(realpath -ms -- "$target")" = "$target" ] || exit 1
    case $target in "$source_root"|"$source_root"/*) exit 1;; esac
    for root in "$project_root" "$checkout_root"; do
        if [ -n "$root" ]; then
            case $target in "$root"|"$root"/*) exit 1;; esac
        fi
    done
    if [ -L "$target" ]; then
        [ "${2-}" = link ] || exit 1
    fi
    until [ "$target" = "$activation_home" ]; do
        if [ -e "$target" ] || [ -L "$target" ]; then
            [ "$(stat -c %u -- "$target")" = "$activation_uid" ] || exit 1
        fi
        target=${target%/*}
        [ ! -L "$target" ] || exit 1
        [ ! -e "$target" ] || [ -d "$target" ] || exit 1
    done
)
