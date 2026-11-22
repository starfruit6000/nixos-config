# Sourced by install.sh. Only installs Nix; Home Manager owns the user profile.
bootstrap_error() {
    printf '%s\n' "Dotfiles setup: $1" "Retry: $source_root/install.sh" >&2
    exit 1
}

ensure_nix() {
    command -v nix >/dev/null 2>&1 && return 0
    if [ -x "$HOME/.nix-profile/bin/nix" ]; then
        PATH="$HOME/.nix-profile/bin:$PATH"
        export PATH
        return 0
    fi
    nix_version=2.28.5
    case "$(uname -s)/$(uname -m)" in
        Linux/x86_64) nix_target=x86_64-linux
            nix_digest=2b7e9fda8e17e2143c302a700908e86698c265b5862fc7e6b805942aceef6668;;
        Linux/aarch64) nix_target=aarch64-linux
            nix_digest=a7d20e2897de8044ed35a481d455e88130b6d70e40f2470d1b7c26727f6c8d8c;;
        *) bootstrap_error 'Install Nix manually on this platform.';;
    esac
    (
        tmp=$(mktemp -d) || exit 1
        trap 'rm -rf -- "$tmp"' EXIT
        archive=nix-$nix_version-$nix_target.tar.xz
        curl -q -fsSL --proto '=https' --proto-redir '=https' \
            --connect-timeout 10 --max-time 180 \
            "https://releases.nixos.org/nix/nix-$nix_version/$archive" \
            -o "$tmp/$archive" &&
            printf '%s  %s\n' "$nix_digest" "$tmp/$archive" | sha256sum --check --status ||
            bootstrap_error 'Could not download and verify the pinned Nix archive.'
        tar -xJf "$tmp/$archive" -C "$tmp" ||
            bootstrap_error 'Could not unpack the Nix archive.'
        if [ ! -d /nix ]; then
            sudo -n install -d -m 0755 -o "$(id -u)" -g "$(id -g)" /nix ||
                bootstrap_error 'Install Nix first, or use a container that can initialize /nix noninteractively.'
        fi
        if [ ! -w /nix ]; then
            bootstrap_error 'The existing /nix is not writable. Make the existing Nix installation available on PATH.'
        fi
        NIX_INSTALLER_NO_MODIFY_PROFILE=1 \
            sh "$tmp/nix-$nix_version-$nix_target/install" --no-daemon --yes
    ) || bootstrap_error 'Nix bootstrap failed.'
    PATH="$HOME/.nix-profile/bin:$PATH"
    export PATH
    command -v nix >/dev/null 2>&1 || bootstrap_error 'Nix is not available after bootstrap.'
}
