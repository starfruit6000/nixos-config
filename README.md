# nixos-config

## Running the agent harness in a sandbox

### Setting up MCP connections

This only needs to be done once
```sh
bash -c '
  read -r -s -p "GitHub PAT: " github_pat || exit 1
  printf "\n"
  [ -n "$github_pat" ] || exit 1
  printf "%s" "$github_pat" | podman secret create codex-github-pat -
'
```

### Running the devcontainer

The harness is isolated with Podman directly. From the repository root:

```sh
podman build -t agent-sandbox .
podman run --rm -it \
  --userns=keep-id:uid=1000,gid=1000 \
  --volume "$PWD:/workspace:ro" \
  --secret codex-github-pat,type=env,target=CODEX_GITHUB_PAT \
  agent-sandbox
```

The repository is mounted read-only at `/workspace`, and the container runs as uid/gid 1000.
