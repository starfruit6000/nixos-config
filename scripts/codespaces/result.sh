# Sourced by install.sh. Callers supply only sanitized diagnostic text.
incomplete() {
    printf 'Dotfiles incomplete [%s]: %s. %s\nRetry: ' "$1" "$2" "$3" >&2
    # Print a shell-quoted invocation regardless of spaces or apostrophes in the path.
    printf "'%s'\n" "$(printf '%s' "$source_root/install.sh" | sed "s/'/'\\\\''/g")" >&2
    exit 1
}

applied() {
    printf '%s\n' 'Portable dotfiles applied. Git config installed; verify its effective settings in a new terminal.'
}
