#!/bin/sh
# Reports any portable-profile tools missing from PATH. Run it from a fresh
# login shell (`bash -l`) so it sees what a newly opened terminal would.
missing=
for tool in zsh tmux git nvim gh specify opencode agy codex copilot; do
    command -v "$tool" >/dev/null 2>&1 || missing="$missing $tool"
done
if [ -n "$missing" ]; then
    printf 'Missing from a fresh login shell:%s\n' "$missing" >&2
    exit 1
fi
printf '%s\n' 'All portable-profile tools found.'
