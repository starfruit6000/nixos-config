# Add a stable managed block without claiming ownership of surrounding lines.
shell_quote() {
    printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"
}

merge_block() (
    dst=$1
    id=$2
    body=$3
    safe_target "$dst" ||
        incomplete preflight "$dst" 'Move the conflicting file aside before retrying'
    begin="# >>> codespaces-dotfiles:$id >>>"
    end="# <<< codespaces-dotfiles:$id <<<"
    out=$(mktemp -- "$stage/config.XXXXXXXX")
    block=$(mktemp -- "$stage/block.XXXXXXXX")
    printf '%s\n%s\n%s\n' "$begin" "$body" "$end" > "$block"
    if [ -e "$dst" ]; then
        [ -f "$dst" ] && [ -r "$dst" ] ||
            incomplete preflight "$dst" 'Use a readable regular file'
        cp -p -- "$dst" "$out"
        if grep -Fxq -- "$begin" "$dst" || grep -Fxq -- "$end" "$dst"; then
            extract=$(mktemp -- "$stage/block.XXXXXXXX")
            awk -v begin="$begin" -v end="$end" \
                '$0==begin { if (active || ++starts!=1) exit 1; active=1 }
                 active { print }
                 $0==end { if (!active) exit 1; active=0; ++ends }
                 END { if (starts!=1 || ends!=1 || active) exit 1 }' "$dst" > "$extract" ||
                incomplete preflight "$dst" 'Restore the managed block, or remove both markers and its contents'
            if ! cmp -s -- "$extract" "$block"; then
                [ "$(previous_entry "$dst")" = "$(fingerprint "$dst")" ] ||
                    incomplete preflight "$dst" 'Restore the managed block, or remove both markers and its contents'
                awk -v begin="$begin" -v end="$end" -v block="$block" '
                    $0==begin { while ((getline line < block)>0) print line; active=1 }
                    !active { print }
                    $0==end { active=0 }' "$dst" > "$out"
            fi
        else
            printf '\n' >> "$out"
            cat -- "$block" >> "$out"
        fi
    else
        cat -- "$block" > "$out"
    fi
    plan_replace "$dst" "$out" "$id" merge
)

plan_config() {
    portable=$source_root/dotfiles/portable
    for file in zsh.zsh tmux.conf gitconfig init.lua editor-defaults; do
        [ -r "$portable/$file" ] ||
            incomplete preflight "$portable/$file" 'Use a complete personal dotfiles checkout'
    done
    editor=$(cat -- "$portable/editor-defaults")
    [ -n "$editor" ] ||
        incomplete preflight editor-defaults 'Specify a shell editor command'
    bin_dir=$state_dir/bin
    profile=$state_dir/profile
    for file in zsh.zsh tmux.conf gitconfig; do
        plan_replace "$profile/$file" "$portable/$file" "$file"
    done

    nvim_dir=$config_dir/nvim
    if [ -e "$nvim_dir/init.vim" ] || [ -L "$nvim_dir/init.vim" ]; then
        incomplete preflight "$nvim_dir/init.vim" 'Move the conflicting Neovim init aside'
    fi
    plan_replace "$nvim_dir/init.lua" "$portable/init.lua" init.lua

    git_file=${GIT_CONFIG_GLOBAL:-$activation_home/.gitconfig}
    case $profile in *'
'*) incomplete preflight "$profile" 'Use a config path without line breaks';; esac
    git_fragment=$(printf '%s' "$profile/gitconfig" | sed 's/[\\"]/\\&/g')
    merge_block "$git_file" git "$(printf '[include]\n    path = "%s"' "$git_fragment")"

    tmux_file=$activation_home/.tmux.conf
    if [ ! -e "$tmux_file" ] && [ ! -L "$tmux_file" ] &&
        { [ -e "$config_dir/tmux/tmux.conf" ] || [ -L "$config_dir/tmux/tmux.conf" ]; }; then
        tmux_file=$config_dir/tmux/tmux.conf
    fi
    tmux_fragment=$(printf '%s' "$profile/tmux.conf" | sed 's/[\\"$]/\\&/g')
    merge_block "$tmux_file" tmux "source-file \"$tmux_fragment\""

    shell_src=$stage/shell.sh
    {
        printf 'export EDITOR=%s\nVISUAL=$EDITOR\nSUDO_EDITOR=$EDITOR\nexport VISUAL SUDO_EDITOR\n' "$(shell_quote "$editor")"
        printf 'case :$PATH: in *:%s:*) ;; *) PATH=$PATH:%s; export PATH ;; esac\n' \
            "$(shell_quote "$bin_dir")" "$(shell_quote "$bin_dir")"
        printf 'if [ -n "${ZSH_VERSION-}" ]; then . %s; fi\n' "$(shell_quote "$profile/zsh.zsh")"
    } > "$shell_src"
    plan_replace "$profile/shell.sh" "$shell_src" shell.sh
    shell_line=". $(shell_quote "$profile/shell.sh")"
    merge_block "${ZDOTDIR:-$activation_home}/.zshrc" shell "$shell_line"
    merge_block "$activation_home/.bashrc" shell "$shell_line"
    login=$activation_home/.profile
    for file in .bash_profile .bash_login; do
        if [ -e "$activation_home/$file" ] || [ -L "$activation_home/$file" ]; then
            login=$activation_home/$file
            break
        fi
    done
    merge_block "$login" shell "$shell_line"
}

verify_config() (
    for tool in zsh tmux git nvim; do
        chosen=$(cat "$stage/tools/$tool")
        [ -x "$chosen" ] || { printf '%s\n' "$tool"; exit 1; }
    done
    cmp -s -- "$portable/gitconfig" "$profile/gitconfig" &&
        grep -Fqx -- "    path = \"$git_fragment\"" "$git_file" ||
        { printf '%s\n' 'git include'; exit 1; }
    zsh=$(cat "$stage/tools/zsh")
    tmux=$(cat "$stage/tools/tmux")
    nvim=$(cat "$stage/tools/nvim")
    # Probe managed inputs in isolation: existing startup files may run Git.
    timeout 10 "$zsh" -f -c '. "$1"; alias k >/dev/null' _ "$profile/shell.sh" >/dev/null 2>&1 ||
        { printf '%s\n' 'zsh alias and umask'; exit 1; }
    sock_dir=$(mktemp -d "${TMPDIR:-/tmp}/dotfiles-tmux.XXXXXXXX") ||
        { printf '%s\n' 'tmux verification socket'; exit 1; }
    sock=$sock_dir/socket
    trap 'timeout 5 "$tmux" -S "$sock" kill-server >/dev/null 2>&1 || :; rm -rf -- "$sock_dir"' EXIT
    timeout 10 "$tmux" -S "$sock" -f "$profile/tmux.conf" new-session -d -s verify /bin/sh >/dev/null 2>&1 ||
        { printf '%s\n' 'tmux mouse'; exit 1; }
    mouse=$(timeout 5 "$tmux" -S "$sock" show-options -gv mouse 2>/dev/null) || mouse=
    [ "$mouse" = on ] || { printf '%s\n' 'tmux mouse'; exit 1; }
    timeout 10 "$nvim" --headless -u "$nvim_dir/init.lua" -i NONE --noplugin \
        '+lua if vim.o.clipboard ~= "unnamedplus" then vim.cmd("cquit") end' +qa >/dev/null 2>&1 ||
        { printf '%s\n' 'nvim clipboard'; exit 1; }
)
