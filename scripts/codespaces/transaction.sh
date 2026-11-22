# Operations are planned into a private staging tree. Published records are
# immutable until the journal is committed, so recovery can replay idempotently.
fingerprint() (
    if [ -L "$1" ]; then
        printf 'link:'
        readlink -- "$1" | sha256sum | cut -d ' ' -f 1
    elif [ -f "$1" ]; then
        printf 'file:%s:' "$(stat -c %a -- "$1")"
        sha256sum < "$1" | cut -d ' ' -f 1
    elif [ ! -e "$1" ]; then
        printf '%s\n' absent
    else
        exit 1
    fi
)

atomic_copy() (
    tmp=$(mktemp -- "${2%/*}/.codespaces-dotfiles.XXXXXXXX") || exit 1
    trap 'rm -f -- "$tmp"' EXIT
    cp -P --preserve=mode --remove-destination -- "$1" "$tmp" &&
        mv -fT -- "$tmp" "$2"
)

valid_record() (
    [ -d "$1" ] && [ ! -L "$1" ] &&
        [ "$(stat -c %u -- "$1")" = "$activation_uid" ] || exit 1
    for name in path before after source; do
        [ -f "$1/$name" ] && [ ! -L "$1/$name" ] &&
            [ "$(stat -c %u -- "$1/$name")" = "$activation_uid" ] || exit 1
    done
    target=$(cat "$1/path")
    safe_target "$target" link
)

recover() {
    [ -e "$journal" ] || [ -L "$journal" ] || return 0
    [ -d "$journal" ] && [ ! -L "$journal" ] &&
        [ "$(stat -c %u -- "$journal")" = "$activation_uid" ] ||
        incomplete recovery "$journal" 'Inspect the recovery directory ownership before retrying'
    for rec in "$journal"/*; do
        [ -e "$rec" ] || [ -L "$rec" ] || continue
        valid_record "$rec" ||
            incomplete recovery "$rec" 'Inspect the invalid recovery record before retrying'
        target=$(cat "$rec/path")
        prev=$(cat "$rec/before")
        next=$(cat "$rec/after")
        actual=$(fingerprint "$target") ||
            incomplete recovery "$target" 'Move the conflicting destination aside before retrying'
        if [ "$prev" != absent ] && [ "$(fingerprint "$rec/backup")" != "$prev" ]; then
            incomplete recovery "$rec" 'The original backup could not be verified'
        fi
        if [ "$actual" != "$prev" ] && [ "$actual" != "$next" ]; then
            incomplete recovery "$target" 'Preserve local changes and resolve the recovery conflict before retrying'
        fi
    done
    for rec in "$journal"/*; do
        [ -e "$rec" ] || continue
        target=$(cat "$rec/path")
        prev=$(cat "$rec/before")
        [ "$(fingerprint "$target")" != "$prev" ] || continue
        if [ "$prev" = absent ]; then
            rm -f -- "$target"
        else
            atomic_copy "$rec/backup" "$target"
        fi || incomplete recovery "$target" 'Could not restore the previous destination'
    done
    retire_journal
}

retire_journal() {
    retired=$(mktemp -d -- "$state_dir/retired.XXXXXXXX") || return 1
    mv -T -- "$journal" "$retired/journal" || return 1
    rm -rf -- "$retired"
}

begin_transaction() {
    umask 077
    mkdir -p -- "$state_dir"
    safe_target "$state_dir/activation.lock" ||
        incomplete preflight "$state_dir/activation.lock" 'Move the unexpected activation lock aside'
    exec 9>>"$state_dir/activation.lock"
    flock -n 9 || incomplete preflight "$state_dir" 'Wait for the running activation to finish'
    journal=$state_dir/journal
    manifest=$state_dir/manifest
    safe_target "$manifest" ||
        incomplete preflight "$manifest" 'Move the unexpected manifest aside before retrying'
    recover
    stage=$(mktemp -d -- "$state_dir/stage.XXXXXXXX")
    mkdir -- "$stage/ops"
    : > "$stage/manifest"
    trap 'rm -rf -- "$stage"' EXIT
    trap 'exit 1' HUP INT TERM
}

ownership_key() (
    printf '%s' "$1" | sha256sum | cut -d ' ' -f 1
)

previous_entry() (
    [ -f "$manifest" ] || exit 0
    key=$(ownership_key "$1")
    awk -F '\t' -v key="$key" '$1 == key {print $2; exit}' "$manifest"
)

# plan_replace DESTINATION STAGED_SOURCE SOURCE_ID [merge]
# "merge" is reserved for callers that have already checked their owned block.
plan_replace() (
    dst=$1
    new=$2
    source_id=$3
    mode=${4-}
    safe_target "$dst" link ||
        incomplete preflight "$dst" 'Move the conflicting destination or use a safe user directory'
    key=$(ownership_key "$dst")
    before=$(fingerprint "$dst") ||
        incomplete preflight "$dst" 'Move the conflicting destination aside'
    owned=$(previous_entry "$dst")
    if [ "$before" != absent ] && [ "$owned" != "$before" ] && [ "$mode" != merge ]; then
        incomplete preflight "$dst" 'Preserve or move the conflicting file before retrying'
    fi
    after=$(fingerprint "$new") || return 1
    if [ "$dst" != "$manifest" ] && [ "$after" != absent ]; then
        printf '%s\t%s\t%s\n' "$key" "$after" "$source_id" >> "$stage/manifest"
    fi
    [ "$before" != "$after" ] || return 0
    rec=$stage/ops/$key
    mkdir -- "$rec" || return 1
    printf '%s\n' "$dst" > "$rec/path"
    printf '%s\n' "$before" > "$rec/before"
    printf '%s\n' "$after" > "$rec/after"
    printf '%s\n' "$source_id" > "$rec/source"
    if [ "$after" != absent ]; then cp -P --preserve=mode -- "$new" "$rec/new"; fi
    if [ "$before" != absent ]; then cp -P --preserve=mode -- "$dst" "$rec/backup"; fi
)

publish() {
    plan_replace "$manifest" "$stage/manifest" manifest merge
    mv -T -- "$stage/ops" "$journal" ||
        incomplete publish "$journal" 'An activation is already in progress'
    for rec in "$journal"/*; do
        [ -e "$rec" ] || continue
        target=$(cat "$rec/path")
        if ! valid_record "$rec" ||
            [ "$(fingerprint "$target")" != "$(cat "$rec/before")" ] ||
            ! mkdir -p -- "${target%/*}" ||
            ! publish_record "$rec" "$target"; then
            recover
            incomplete publish "$target" 'Resolve the destination conflict or permission error'
        fi
    done
}

publish_record() {
    if [ "$(cat "$1/after")" = absent ]; then
        rm -f -- "$2"
    else
        atomic_copy "$1/new" "$2"
    fi
}
