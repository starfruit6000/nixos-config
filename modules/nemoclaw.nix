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

  # Child runner invoked by local-credential-helper.mts with GEMINI_API_KEY in env.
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

    model="gemini-3.6-flash"
    accept_flag=false
    extra_args=()
    while [ "$#" -gt 0 ]; do
      case "$1" in
        --yes-i-accept-third-party-software)
          accept_flag=true
          shift
          ;;
        --model)
          if [ "$#" -lt 2 ] || [ -z "$2" ]; then
            echo "error: --model requires a value" >&2
            exit 2
          fi
          model="$2"
          shift 2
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

    export NEMOCLAW_AGENT="hermes"
    export NEMOCLAW_PROVIDER="gemini"
    export NEMOCLAW_MODEL="$model"
    export NEMOCLAW_SANDBOX_NAME="hermes"
    export NEMOCLAW_POLICY_TIER="balanced"
    export NEMOCLAW_GATEWAY_RUNTIME="podman"
    export NEMOCLAW_DISABLE_TELEMETRY="1"
    export NEMOCLAW_NON_INTERACTIVE="1"

    if [ "$accept_flag" = true ]; then
      export NEMOCLAW_YES="1"
      export NEMOCLAW_ACCEPT_THIRD_PARTY_SOFTWARE="1"
    fi

    exec "${nemoclawPkg}/bin/nemohermes" onboard "''${extra_args[@]}"
  '';

  # User-facing onboarding helper for t14gen3: collects GEMINI_API_KEY via NVIDIA's
  # reviewed loopback credential form and runs non-interactive Hermes onboarding on Podman.
  nemohermesOnboard = pkgs.writeShellScriptBin "nemohermes-onboard" ''
    set -euo pipefail

    default_model="''${NEMOCLAW_MODEL:-gemini-3.6-flash}"

    usage() {
      cat <<EOF
Usage: nemohermes-onboard [--yes] [--model MODEL] [-- EXTRA_NEMOCLAW_ARGS...]

Launches NVIDIA's reviewed loopback credential form to collect GEMINI_API_KEY
(from https://aistudio.google.com/app/apikey) securely (never in shell history or
files), then runs non-interactive Hermes onboarding for t14gen3 with:
  - Agent:     hermes
  - Provider:  gemini (Google AI Studio)
  - Model:     $default_model
  - Sandbox:   hermes
  - Policy:    balanced
  - Runtime:   podman (rootless)
  - Telemetry: disabled (NEMOCLAW_DISABLE_TELEMETRY=1)

Options:
  --yes          Accept third-party software notice and confirm non-interactive onboarding
  --model MODEL  Override Gemini model ID (default: gemini-3.6-flash, or \$NEMOCLAW_MODEL)
  -h,--help      Show this help
EOF
    }

    accepted=false
    model="$default_model"
    extra_args=()
    while [ "$#" -gt 0 ]; do
      case "$1" in
        --yes)
          accepted=true
          shift
          ;;
        --model)
          if [ "$#" -lt 2 ] || [ -z "$2" ]; then
            echo "error: --model requires a value" >&2
            exit 2
          fi
          model="$2"
          shift 2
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
        "third-party software inside the 'hermes' OpenShell sandbox (Google Gemini / $model, Balanced policy)."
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
    echo "GEMINI_API_KEY (from https://aistudio.google.com/app/apikey), click Preview"
    echo "Credentials, then Confirm and Run Approved Command."

    exec "${pkgs.nodejs}/bin/node" "${credentialHelper}" \
      --execution-profile account-home \
      --cwd "$HOME" \
      --form "${credentialForm}" \
      --field GEMINI_API_KEY:secret \
      -- "${onboardRunner}" --yes-i-accept-third-party-software --model "$model" -- "''${extra_args[@]}"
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
