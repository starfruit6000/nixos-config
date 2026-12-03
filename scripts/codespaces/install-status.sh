# Sourced by install.sh. Tells people already logged into a Codespace that the
# dotfiles install is still running, and when it has finished. Does nothing
# outside Codespaces. Best effort: callers ignore failures.

install_status_file=${install_status_file:-${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/install-status}
install_status_log=/workspaces/.codespaces/.persistedshare/creation.log
# Terminals to notify; overridable so tests can use plain files.
install_status_ptys=${install_status_ptys:-/dev/pts}
install_status_marker='>>> dotfiles install status >>>'

install_status_active() {
    [ "${CODESPACES-}" = true ] || [ -d /workspaces/.codespaces ]
}

install_status_write() {
    mkdir -p -- "${install_status_file%/*}" && printf '%s\n' "$1" > "$install_status_file"
}

# Write to every terminal this user owns; background writes so a stuck one
# cannot block the installer.
install_status_notify() {
    for tty in "$install_status_ptys"/[0-9]*; do
        [ -O "$tty" ] && [ -w "$tty" ] || continue
        ( printf '\r\n%s\r\n' "$1" > "$tty" ) >/dev/null 2>&1 &
    done
}

# Appends the login notice to ~/.bashrc. Skipped unless it is a plain writable
# file: Home Manager replaces it with a read-only symlink once the first install
# finishes, which also ends the notice.
install_status_hook() {
    rc=$HOME/.bashrc
    { [ -f "$rc" ] && [ ! -L "$rc" ] && [ -w "$rc" ]; } || return 0
    ! grep -qF "$install_status_marker" "$rc" || return 0
    cat >> "$rc" <<'EOF'

# >>> dotfiles install status >>>
case $- in *i*)
    _f=${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/install-status
    _state= _pid=
    [ ! -r "$_f" ] || read -r _state _pid < "$_f"
    if [ "$_state" = running ] && ! grep -qa install.sh "/proc/$_pid/cmdline" 2>/dev/null; then
        _state=interrupted
    fi
    case $_state in
        running)
            echo 'Dotfiles install is still running; its tools are not available yet.'
            echo 'You will be told here when it finishes. Progress: tail -f /workspaces/.codespaces/.persistedshare/creation.log' ;;
        failed | interrupted)
            echo "The dotfiles install did not succeed. See /workspaces/.codespaces/.persistedshare/creation.log" ;;
    esac
    unset _f _state _pid ;;
esac
# <<< dotfiles install status <<<
EOF
}

# Records that the install is running (with its PID, so a killed install is not
# reported as running forever) and adds the login notice.
install_status_begin() {
    install_status_active || return 0
    install_status_write "running $$" || return 1
    install_status_hook || :
}

# $1: succeeded or failed.
install_status_end() {
    install_status_active || return 0
    install_status_write "$1" || return 1
    case $1 in
        succeeded) install_status_notify 'Dotfiles install finished. Open a new shell or run: exec bash -l' ;;
        *) install_status_notify "Dotfiles install failed. See $install_status_log" ;;
    esac
}
