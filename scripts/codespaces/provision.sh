verified_download() (
    file=$1 digest=$2 url=$3
    case $digest in *[!a-f0-9]*) exit 1;; esac
    [ "${#digest}" -eq 64 ] || exit 1
    curl -q -fsSL --proto '=https' --proto-redir '=https' \
        --connect-timeout 10 --max-time 120 -- "$url" > "$file" || exit 1
    actual=$(sha256sum < "$file") || exit 1
    [ "${actual%% *}" = "$digest" ]
)

plan_tools() {
    for tool in zsh tmux git nvim; do
        case " $missing " in
            *" $tool "*)
                lock=$source_root/scripts/codespaces/locks/$lock_platform/$tool.lock
                [ -s "$lock" ] || incomplete preflight "$tool on $platform" 'Use a project image supplying this tool'
                key=$(cat -- "$lock" "$source_root/scripts/codespaces/locks/$lock_platform/bootstrap.lock" |
                    sha256sum | cut -d ' ' -f 1)
                prefix=$state_dir/prefixes/$tool-$key
                safe_target "$prefix" && safe_target "$prefix/.verified" ||
                    incomplete preflight "$prefix" 'Move the unexpected prefix aside'
                printf '%s\n' "$prefix" > "$stage/tools/$tool.prefix"
                printf '%s\n' "$prefix/bin/$tool" > "$stage/tools/$tool"
                ln -s -- "$prefix/bin/$tool" "$stage/tools/$tool.link"
                plan_replace "$bin_dir/$tool" "$stage/tools/$tool.link" "$tool fallback"
                ;;
            *)
                if [ -n "$(previous_entry "$bin_dir/$tool")" ]; then
                    plan_replace "$bin_dir/$tool" "$stage/tools/absent" "$tool fallback"
                fi
                ;;
        esac
    done
}

stage_tools() (
    pack=$stage/packages
    for tool in $missing; do
        prefix=$(cat -- "$stage/tools/$tool.prefix")
        expected=$(cat -- "$stage/tools/$tool")
        if [ -f "$prefix/.verified" ] && [ -x "$expected" ] &&
            [ "$(fingerprint "$expected")" = "$(cat "$prefix/.verified")" ]; then
            continue
        fi
        if [ ! -x "$pack/bin/micromamba" ]; then
            mkdir -p -- "$pack"
            read -r digest url < "$source_root/scripts/codespaces/locks/$lock_platform/bootstrap.lock"
            verified_download "$pack/bootstrap.tar.bz2" "$digest" "$url" &&
                tar -xjf "$pack/bootstrap.tar.bz2" -C "$pack" bin/micromamba ||
                incomplete provisioning micromamba 'Restore download access or check the pinned bootstrap digest'
        fi
        mkdir -p -- "$pack/artifacts" "${prefix%/*}"
        printf '%s\n' '@EXPLICIT' > "$pack/explicit"
        while read -r digest url extra; do
            case $url in
                https://conda.anaconda.org/conda-forge/linux-64/*|https://conda.anaconda.org/conda-forge/noarch/*) ;;
                *) incomplete provisioning "$tool" 'Use a reviewed package lock';;
            esac
            file=$pack/artifacts/${url##*/}
            [ -z "$extra" ] &&
                { [ -f "$file" ] || verified_download "$file" "$digest" "$url"; } &&
                [ "$(sha256sum < "$file" | cut -d ' ' -f 1)" = "$digest" ] ||
                incomplete provisioning "$tool" 'Restore package download access or check the locked digest'
            # Reject package lifecycle scripts before the package manager can link them.
            if [ ! -d "$file.reviewed" ]; then
                "$pack/bin/micromamba" package extract --no-rc "$file" "$file.reviewed" \
                    > "$pack/tool.log" 2>&1 ||
                    incomplete provisioning "$tool" 'Cannot inspect the verified package archive'
            fi
            if find "$file.reviewed" \( -name '*-pre-link.sh' -o -name '*-post-link.sh' -o -name '*-pre-unlink.sh' \) |
                grep -q .; then
                incomplete provisioning "$tool" 'The lock contains an unsupported package lifecycle script'
            fi
            # Explicit file URLs must be percent-encoded (including spaces in HOME).
            uri=$(printf '%s' "$file" | sed 's/%/%25/g; s/ /%20/g; s/#/%23/g; s/?/%3F/g')
            printf 'file://%s\n' "$uri" >> "$pack/explicit"
        done < "$source_root/scripts/codespaces/locks/$lock_platform/$tool.lock"
        [ ! -e "$prefix" ] ||
            incomplete provisioning "$prefix" 'Move the incomplete or altered private prefix aside before retrying'
        if ! "$pack/bin/micromamba" create --no-rc --no-env --offline -y \
            -r "$pack/root" -p "$prefix" -f "$pack/explicit" > "$pack/tool.log" 2>&1 ||
            [ ! -x "$expected" ] ||
            ! fingerprint "$expected" > "$prefix/.verified"; then
            rm -rf -- "$prefix"
            incomplete provisioning "$tool" 'Cannot activate the locked package; retry on a supported devcontainer'
        fi
    done
)
