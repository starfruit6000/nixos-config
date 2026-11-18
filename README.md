# nixos-config

## Running the agent harness in a sandbox

The harness is isolated with Podman directly. From the repository root:

```sh
podman build -t agent-sandbox .
podman run --rm -it \
  --userns=keep-id:uid=1000,gid=1000 \
  --volume "$PWD:/workspace:ro" \
  agent-sandbox
```

The repository is mounted read-only at `/workspace`, and the container runs as uid/gid 1000.
