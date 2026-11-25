{ config, lib, pkgs, inputs ? {}, ... }:

let
  pins = builtins.fromJSON (builtins.readFile ../pkgs/openshell/pins.json);
  openshellCli = pkgs.callPackage ../pkgs/openshell { };
  agentImage = import ../pkgs/openshell/agent-image.nix { inherit pkgs lib; };

  stateDir = "/home/gorgonzola5000/.local/state/openshell";
  tlsDir = "${stateDir}/tls";

  initCertsScript = pkgs.writeShellScript "openshell-gateway-init" ''
    set -euo pipefail
    mkdir -p "$HOME/.local/state/openshell/tls" "$HOME/.local/share/openshell" "$HOME/.config/openshell"
    chmod 700 "$HOME/.local/state/openshell" "$HOME/.local/state/openshell/tls" "$HOME/.local/share/openshell"

    if [ ! -f "$HOME/.local/state/openshell/tls/server/tls.crt" ] \
      || [ ! -f "$HOME/.local/state/openshell/tls/jwt/signing.pem" ]; then
      exec /run/current-system/sw/bin/podman run --rm --userns=keep-id \
        -e HOME="$HOME" \
        -v "$HOME/.local/state/openshell:$HOME/.local/state/openshell" \
        -v "$HOME/.config/openshell:$HOME/.config/openshell" \
        "${pins.images.gateway}" \
        generate-certs \
          --output-dir "$HOME/.local/state/openshell/tls" \
          --server-san 127.0.0.1 \
          --server-san localhost
    fi
  '';

  gatewayToml = ''
    [openshell]
    version = 2

    [openshell.gateway]
    compute_driver = "podman"
    guest_tls_ca = "${tlsDir}/ca.crt"

    [openshell.gateway.tls]
    cert_path = "${tlsDir}/server/tls.crt"
    key_path = "${tlsDir}/server/tls.key"
    client_ca_path = "${tlsDir}/ca.crt"

    [openshell.gateway.mtls_auth]
    enabled = true

    [openshell.gateway.gateway_jwt]
    signing_key_path = "${tlsDir}/jwt/signing.pem"
    public_key_path = "${tlsDir}/jwt/public.pem"
    kid_path = "${tlsDir}/jwt/kid"
    gateway_id = "openshell"

    [openshell.drivers.podman]
    socket_path = "/run/podman/podman.sock"
    sandbox_runtime_image = "${pins.images.sandbox}"
    supervisor_image = "${pins.images.supervisor}"
    health_check_interval_secs = 10
    allow_driver_config = true
    enable_bind_mounts = true

    [openshell.drivers.podman.resource_admission]
    enabled = false
  '';

  mkPolicyYaml = includeKvm:
    let
      rwPaths = [
        "/sandbox"
        "/sandbox/workspace"
        "/tmp"
        "/nix/var"
      ] ++ lib.optional includeKvm "/dev/kvm";
      rwYaml = lib.concatMapStringsSep "\n" (p: "    - ${p}") rwPaths;
    in
    ''
      version: 1
      filesystem_policy:
        include_workdir: true
        read_only:
          - /bin
          - /etc
          - /lib
          - /lib64
          - /nix/store
          - /usr
        read_write:
      ${rwYaml}
      landlock:
        compatibility: hard_requirement
      process:
        run_as_user: "sandbox"
        run_as_group: "sandbox"
      network_policies:
        github:
          endpoints:
            - host: github.com
              port: 443
            - host: api.github.com
              port: 443
            - host: api.githubcopilot.com
              port: 443
            - host: objects.githubusercontent.com
              port: 443
            - host: raw.githubusercontent.com
              port: 443
            - host: codeload.github.com
              port: 443
          binaries:
            - path: /nix/store/*/bin/*
            - path: /nix/store/*/libexec/git-core/*
            - path: /bin/*
        nix_caches:
          endpoints:
            - host: cache.nixos.org
              port: 443
            - host: channels.nixos.org
              port: 443
            - host: releases.nixos.org
              port: 443
          binaries:
            - path: /nix/store/*/bin/*
            - path: /nix/store/*/libexec/git-core/*
            - path: /bin/*
        model_providers:
          endpoints:
            - host: api.openai.com
              port: 443
            - host: chatgpt.com
              port: 443
            - host: api.anthropic.com
              port: 443
            - host: generativelanguage.googleapis.com
              port: 443
            - host: oauth2.googleapis.com
              port: 443
            - host: www.googleapis.com
              port: 443
            - host: cloudcode-pa.googleapis.com
              port: 443
            - host: daily-cloudcode-pa.googleapis.com
              port: 443
            - host: aicode.googleapis.com
              port: 443
            - host: accounts.google.com
              port: 443
            - host: openrouter.ai
              port: 443
          binaries:
            - path: /nix/store/*/bin/*
            - path: /nix/store/*/libexec/git-core/*
            - path: /bin/*
    '';

  quadletUnit = ''
    [Unit]
    Description=OpenShell Gateway (Rootless Podman Quadlet, mTLS)
    Requires=podman.socket
    After=podman.socket

    [Container]
    Image=${pins.images.gateway}
    ContainerName=openshell-gateway
    UserNS=keep-id
    Network=host
    Exec=--bind-address 127.0.0.1 --port 17670
    Environment=HOME=%h
    Environment=OPENSHELL_GRPC_ENDPOINT=https://127.0.0.1:17670
    Environment=OPENSHELL_GATEWAY_CONFIG=/etc/openshell/gateway.toml
    Environment=OPENSHELL_DB_URL=sqlite:%h/.local/state/openshell/openshell.db?mode=rwc
    Volume=%t/podman/podman.sock:/run/podman/podman.sock
    Volume=/etc/openshell/gateway.toml:/etc/openshell/gateway.toml:ro
    Volume=%h/.local/state/openshell:%h/.local/state/openshell
    Volume=%h/.local/share/openshell:%h/.local/share/openshell
    Volume=%h/.config/openshell:%h/.config/openshell

    [Service]
    ExecStartPre=${initCertsScript}
    Restart=on-failure
    RestartSec=5

    [Install]
    WantedBy=default.target
  '';

  agentSandboxScript = pkgs.writeShellScriptBin "agent-sandbox" ''
    set -euo pipefail

    IMAGE_REF="localhost/nixos-config-openshell-agent:latest"
    IMAGE_ARCHIVE="${agentImage}"
    GATEWAY_URL="https://127.0.0.1:17670"
    GATEWAY_NAME="openshell"

    REPO_DIR="$PWD"
    SANDBOX_NAME=""
    POLICY_PATH=""
    ENABLE_KVM=false
    RELOAD_IMAGE=false

    usage() {
      cat <<'EOF'
    Usage: agent-sandbox [OPTIONS] [-- COMMAND [ARGS...]]

    Options:
      --repo PATH        Host repository directory to mount read-write at /sandbox/workspace
                         (default: current working directory)
      --name NAME        Explicit OpenShell sandbox name (default: repo directory name, max 19 chars)
      --policy PATH      Override policy file (default: /etc/openshell/policy.yaml,
                         or /etc/openshell/policy-kvm.yaml when --kvm is set)
      --kvm              Opt in to bind-mounting /dev/kvm read-write for QEMU/KVM VM e2e tests
                         (disabled by default to minimize kernel attack surface)
      --reload-image     Force reloading the Nix-built OCI image into Podman before launch
      -h, --help         Show usage and exit 0
    EOF
    }

    while [ "$#" -gt 0 ]; do
      case "$1" in
        --repo)
          [ "$#" -ge 2 ] || { echo "error: --repo requires a path" >&2; exit 2; }
          REPO_DIR="$2"
          shift 2
          ;;
        --name)
          [ "$#" -ge 2 ] || { echo "error: --name requires a value" >&2; exit 2; }
          SANDBOX_NAME="$2"
          shift 2
          ;;
        --policy)
          [ "$#" -ge 2 ] || { echo "error: --policy requires a path" >&2; exit 2; }
          POLICY_PATH="$2"
          shift 2
          ;;
        --kvm)
          ENABLE_KVM=true
          shift
          ;;
        --reload-image)
          RELOAD_IMAGE=true
          shift
          ;;
        -h|--help)
          usage
          exit 0
          ;;
        --)
          shift
          break
          ;;
        *)
          echo "error: unknown option '$1' (use '--' before sandbox command)" >&2
          usage >&2
          exit 2
          ;;
      esac
    done

    REPO_DIR="$(${pkgs.coreutils}/bin/realpath "$REPO_DIR")"
    if [ ! -d "$REPO_DIR" ]; then
      echo "error: repository path does not exist or is not a directory: $REPO_DIR" >&2
      exit 1
    fi

    HOME_REAL="$(${pkgs.coreutils}/bin/realpath "$HOME")"
    if [ "$REPO_DIR" = "/" ] || [ "$REPO_DIR" = "$HOME_REAL" ]; then
      echo "error: refusing to mount '$REPO_DIR' directly into a sandbox; pass a specific repository directory" >&2
      exit 1
    fi

    if [ -z "$POLICY_PATH" ]; then
      if [ "$ENABLE_KVM" = true ]; then
        POLICY_PATH="/etc/openshell/policy-kvm.yaml"
      else
        POLICY_PATH="/etc/openshell/policy.yaml"
      fi
    fi

    if [ "$ENABLE_KVM" = true ]; then
      if [ ! -c /dev/kvm ] || [ ! -r /dev/kvm ] || [ ! -w /dev/kvm ]; then
        echo "error: --kvm requested, but /dev/kvm is missing or not readable/writable by $(id -un)." >&2
        echo "Ensure kvm-intel is loaded and your user belongs to the 'kvm' group (re-login after nixos-rebuild switch)." >&2
        exit 1
      fi
    fi

    if [ -z "$SANDBOX_NAME" ]; then
      repo_base="$(basename "$REPO_DIR" | tr -cs 'a-zA-Z0-9-' '-' | tr '[:upper:]' '[:lower:]' | sed 's/^-//;s/-$//' | cut -c1-19 | sed 's/-$//')"
      SANDBOX_NAME="''${repo_base:-sandbox}"
    fi

    if [ "$RELOAD_IMAGE" = true ] || ! podman image exists "$IMAGE_REF"; then
      echo "Loading Nix-built sandbox OCI image into Podman..." >&2
      podman load -i "$IMAGE_ARCHIVE" >/dev/null
    fi

    if ! ${openshellCli}/bin/openshell status >/dev/null 2>&1; then
      if ! ${openshellCli}/bin/openshell gateway select "$GATEWAY_NAME" >/dev/null 2>&1; then
        ${openshellCli}/bin/openshell gateway add "$GATEWAY_URL" --local --name "$GATEWAY_NAME"
        ${openshellCli}/bin/openshell gateway select "$GATEWAY_NAME"
      fi
    fi

    if [ "$ENABLE_KVM" = true ]; then
      DRIVER_CONFIG="$(${pkgs.jq}/bin/jq -nc \
        --arg repo "$REPO_DIR" \
        '{
          podman: {
            mounts: [
              { type: "bind", source: $repo, target: "/sandbox/workspace", read_only: false },
              { type: "bind", source: "/dev/kvm", target: "/dev/kvm", read_only: false }
            ]
          }
        }')"
    else
      DRIVER_CONFIG="$(${pkgs.jq}/bin/jq -nc \
        --arg repo "$REPO_DIR" \
        '{
          podman: {
            mounts: [
              { type: "bind", source: $repo, target: "/sandbox/workspace", read_only: false }
            ]
          }
        }')"
    fi

    if [ "$#" -gt 0 ]; then
      exec ${openshellCli}/bin/openshell sandbox create \
        --name "$SANDBOX_NAME" \
        --from "$IMAGE_REF" \
        --policy "$POLICY_PATH" \
        --driver-config-json "$DRIVER_CONFIG" \
        -- "$@"
    else
      exec ${openshellCli}/bin/openshell sandbox create \
        --name "$SANDBOX_NAME" \
        --from "$IMAGE_REF" \
        --policy "$POLICY_PATH" \
        --driver-config-json "$DRIVER_CONFIG"
    fi
  '';
in
{
  boot.kernelModules = [ "kvm-intel" ];

  users.users.gorgonzola5000.extraGroups = [ "kvm" ];

  environment.systemPackages = [
    openshellCli
    agentSandboxScript
    pkgs.curl
    pkgs.jq
  ];

  environment.etc = {
    "openshell/gateway.toml".text = gatewayToml;
    "openshell/policy.yaml".text = mkPolicyYaml false;
    "openshell/policy-kvm.yaml".text = mkPolicyYaml true;
    "containers/systemd/users/openshell-gateway.container".text = quadletUnit;
  };
}
