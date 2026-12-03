{ lib, pkgs, ... }:

let
  pins = builtins.fromJSON (builtins.readFile ../pkgs/nemoclaw/pins.json);
  nemoclawPkg = pkgs.callPackage ../pkgs/nemoclaw { };

  # Pinned, unmodified NVIDIA reviewed credential helper & form pair (verified by SHA-256).
  credentialHelper = pkgs.fetchurl {
    url = pins.credentialHelper.helperUrl;
    sha256 = pins.credentialHelper.helperSha256;
  };
  credentialForm = pkgs.fetchurl {
    url = pins.credentialHelper.formUrl;
    sha256 = pins.credentialHelper.formSha256;
  };

  # Child runner invoked by local-credential-helper.mts with OPENROUTER_API_KEY in env.
  # Because --execution-profile account-home sanitizes PATH/XDG_RUNTIME_DIR/DOCKER_HOST,
  # restore NixOS system paths and rootless Podman socket wiring here before exec'ing nemohermes.
  onboardRunner = pkgs.writeShellScript "nemohermes-onboard-runner" ''
    set -euo pipefail

    export PATH="/run/wrappers/bin:/run/current-system/sw/bin:${lib.makeBinPath [ pkgs.coreutils ]}:''${PATH:-}"

    uid="$(id -u)"
    export XDG_RUNTIME_DIR="''${XDG_RUNTIME_DIR:-/run/user/$uid}"
    if [ -z "''${DBUS_SESSION_BUS_ADDRESS:-}" ] && [ -S "$XDG_RUNTIME_DIR/bus" ]; then
      export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"
    fi

    if [ -z "''${DOCKER_HOST:-}" ] && command -v podman >/dev/null 2>&1; then
      podman_socket="$(podman info --format '{{.Host.RemoteSocket.Path}}' 2>/dev/null || true)"
      case "$podman_socket" in
        unix:///*) export DOCKER_HOST="$podman_socket" ;;
        /*) export DOCKER_HOST="unix://$podman_socket" ;;
      esac
    fi

    export NEMOCLAW_AGENT="hermes"
    export NEMOCLAW_PROVIDER="openrouter"
    export NEMOCLAW_MODEL="nvidia/nemotron-3.5-super-vl"
    export NEMOCLAW_SANDBOX_NAME="hermes"
    export NEMOCLAW_POLICY_TIER="balanced"
    export NEMOCLAW_GATEWAY_RUNTIME="podman"
    export NEMOCLAW_DISABLE_TELEMETRY="1"
    export NEMOCLAW_NON_INTERACTIVE="1"

    accept_flag=false
    extra_args=()
    for arg in "$@"; do
      case "$arg" in
        --yes-i-accept-third-party-software)
          accept_flag=true
          ;;
        *)
          extra_args+=("$arg")
          ;;
      esac
    done

    if [ "$accept_flag" = true ]; then
      export NEMOCLAW_YES="1"
      export NEMOCLAW_ACCEPT_THIRD_PARTY_SOFTWARE="1"
    fi

    exec "${nemoclawPkg}/bin/nemohermes" onboard "''${extra_args[@]}"
  '';

  # User-facing onboarding helper for t14gen3: collects OPENROUTER_API_KEY via NVIDIA's
  # reviewed loopback credential form and runs non-interactive Hermes onboarding on Podman.
  nemohermesOnboard = pkgs.writeShellScriptBin "nemohermes-onboard" ''
    set -euo pipefail

    usage() {
      cat <<'EOF'
Usage: nemohermes-onboard [--yes] [-- EXTRA_NEMOCLAW_ARGS...]

Launches NVIDIA's reviewed loopback credential form to collect OPENROUTER_API_KEY
securely (never in shell history or files), then runs non-interactive Hermes onboarding
for t14gen3 with:
  - Agent:     hermes
  - Provider:  openrouter
  - Model:     nvidia/nemotron-3.5-super-vl
  - Sandbox:   hermes
  - Policy:    balanced
  - Runtime:   podman (rootless)
  - Telemetry: disabled (NEMOCLAW_DISABLE_TELEMETRY=1)

Options:
  --yes     Accept third-party software notice and confirm non-interactive onboarding
  -h,--help Show this help
EOF
    }

    accepted=false
    extra_args=()
    while [ "$#" -gt 0 ]; do
      case "$1" in
        --yes)
          accepted=true
          shift
          ;;
        -h|--help)
          usage
          exit 0
          ;;
        --)
          shift
          extra_args+=("$@")
          break
          ;;
        *)
          extra_args+=("$1")
          shift
          ;;
      esac
    done

    if [ "$accepted" != true ]; then
      printf '%s\n' \
        "Hermes onboarding will pull container images into rootless Podman and install" \
        "third-party software inside the 'hermes' OpenShell sandbox (OpenRouter, Balanced policy)."
      printf "Accept third-party software notice and continue? [y/N] "
      read -r reply
      case "$reply" in
        y|Y|yes|YES) accepted=true ;;
        *)
          echo "Aborted." >&2
          exit 1
          ;;
      esac
    fi

    echo "Starting NVIDIA's reviewed local credential form..."
    echo "Open the one-time http://127.0.0.1 URL printed below in your browser, enter"
    echo "OPENROUTER_API_KEY, click Preview Credentials, then Confirm and Run Approved Command."

    exec "${pkgs.nodejs}/bin/node" "${credentialHelper}" \
      --execution-profile account-home \
      --cwd "$HOME" \
      --form "${credentialForm}" \
      --field OPENROUTER_API_KEY:secret \
      -- "${onboardRunner}" --yes-i-accept-third-party-software "''${extra_args[@]}"
  '';
in
{
  environment.systemPackages = [
    nemoclawPkg
    nemohermesOnboard
    pkgs.nodejs
    pkgs.lsof
  ];

  environment.variables = {
    NEMOCLAW_GATEWAY_RUNTIME = "podman";
    NEMOCLAW_DISABLE_TELEMETRY = "1";
  };
}
