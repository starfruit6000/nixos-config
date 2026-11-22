# Resolve each actual executable independently. A managed fallback is not a
# candidate when looking for tools provided by the project.
project_tool() (
    tool=$1
    rest=$activation_path:
    while [ -n "$rest" ]; do
        dir=${rest%%:*}
        rest=${rest#*:}
        [ -n "$dir" ] || dir=.
        candidate=$dir/$tool
        [ -f "$candidate" ] && [ -x "$candidate" ] || continue
        parent=$(CDPATH='' cd -P -- "$dir" && pwd -P) || continue
        candidate=$parent/$tool
        real=$(realpath -e -- "$candidate") || continue
        case $real in "$state_dir"/prefixes/*) continue;; esac
        case $candidate in "$state_dir"/bin/*) continue;; esac
        owned=$(previous_entry "$candidate")
        if [ -n "$owned" ] && [ "$(fingerprint "$candidate")" = "$owned" ]; then
            continue
        fi
        printf '%s\n' "$candidate"
        exit 0
    done
    exit 1
)

select_tools() {
    mkdir -- "$stage/tools"
    missing=
    for tool in zsh tmux git nvim; do
        if found=$(project_tool "$tool"); then
            case $tool in
                zsh) probe=--version; setting='alias and umask';;
                tmux) probe=-V; setting=mouse;;
                nvim) probe=--version; setting=clipboard;;
                git) probe=;;
            esac
            [ -z "$probe" ] || timeout 5 "$found" "$probe" >/dev/null 2>&1 ||
                incomplete selection "$tool ($setting)" 'Use a project image that can run this tool'
            printf '%s\n' "$found" > "$stage/tools/$tool"
        else
            [ -n "$lock_platform" ] ||
                incomplete selection "$tool on $platform" 'Use x86-64 GNU/Linux or a project image supplying this tool'
            missing="$missing $tool"
        fi
    done
}
