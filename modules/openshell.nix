{ config, lib, pkgs, inputs ? {}, ... }:

let
  pins = builtins.fromJSON (builtins.readFile ../pkgs/openshell/pins.json);
  openshellCli = pkgs.callPackage ../pkgs/openshell { };
  mkPolicyYaml = import ../pkgs/openshell/policy.nix { inherit lib; };
  agentImage = import ../pkgs/openshell/agent-image.nix {
    inherit pkgs lib;
    includeKvm = false;
  };
  agentKvmImage = import ../pkgs/openshell/agent-image.nix {
    inherit pkgs lib;
    includeKvm = true;
  };

  agentImageRef = "localhost/nixos-config-openshell-agent:latest";
  agentKvmImageRef = "localhost/nixos-config-openshell-agent-kvm:latest";
  kvmDriverConfigJson = builtins.toJSON {
    podman = {
      mounts = [
        {
          type = "bind";
          source = "/dev/kvm";
          target = "/dev/kvm";
          read_only = false;
        }
      ];
    };
  };

  stateDir = "/home/gorgonzola5000/.local/state/openshell";
  configDir = "/home/gorgonzola5000/.config/openshell";
  tlsDir = "${stateDir}/tls";

  gatewayMetadataJson = builtins.toJSON {
    name = "openshell";
    gateway_endpoint = "https://127.0.0.1:17670";
    is_remote = false;
    gateway_port = 17670;
    auth_mode = "mtls";
  };

  syncMtlsScript = pkgs.writeShellScript "openshell-sync-mtls" ''
    set -euo pipefail
    export PATH="${lib.makeBinPath [ pkgs.coreutils ]}:''${PATH:-}"

    tls_dir="$HOME/.local/state/openshell/tls"
    mtls_dir="$HOME/.config/openshell/gateways/openshell/mtls"

    mkdir -p "$mtls_dir"
    chmod 700 "$mtls_dir"

    copy_first() {
      local dst="$1"
      local mode="$2"
      shift 2
      for src in "$@"; do
        if [ -f "$src" ]; then
          install -m "$mode" "$src" "$dst"
          return 0
        fi
      done
      return 1
    }

    copy_first "$mtls_dir/ca.crt" 0644 \
      "$tls_dir/ca.crt" \
      "$tls_dir/client/ca.crt" \
      "$tls_dir/ca/tls.crt" || true
    copy_first "$mtls_dir/tls.crt" 0644 \
      "$tls_dir/client/tls.crt" \
      "$tls_dir/client.crt" || true
    copy_first "$mtls_dir/tls.key" 0600 \
      "$tls_dir/client/tls.key" \
      "$tls_dir/client.key" || true
  '';

  initCertsScript = pkgs.writeShellScript "openshell-gateway-init" ''
    set -euo pipefail
    export PATH="/run/wrappers/bin:/run/current-system/sw/bin:${lib.makeBinPath [ pkgs.coreutils ]}:''${PATH:-}"

    mkdir -p "$HOME/.local/state/openshell/tls" "$HOME/.local/share/openshell" "$HOME/.config/openshell/gateways/openshell/mtls"
    chmod 700 "$HOME/.local/state/openshell" "$HOME/.local/state/openshell/tls" "$HOME/.local/share/openshell" "$HOME/.config/openshell/gateways/openshell/mtls"

    if [ ! -f "$HOME/.local/state/openshell/tls/server/tls.crt" ] \
      || [ ! -f "$HOME/.local/state/openshell/tls/jwt/signing.pem" ]; then
      podman run --rm --userns=keep-id \
        -e HOME="$HOME" \
        -v "$HOME/.local/state/openshell:$HOME/.local/state/openshell" \
        -v "$HOME/.config/openshell:$HOME/.config/openshell" \
        "${pins.images.gateway}" \
        generate-certs \
          --output-dir "$HOME/.local/state/openshell/tls" \
          --server-san 127.0.0.1 \
          --server-san localhost
    fi

    ${syncMtlsScript}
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

  openshellBootstrapScript = pkgs.writeShellScript "openshell-bootstrap" ''
    set -euo pipefail

    export PATH="/run/wrappers/bin:/run/current-system/sw/bin:${lib.makeBinPath [ openshellCli pkgs.coreutils ]}:''${PATH:-}"

    STATE_DIR="$HOME/.local/state/openshell"
    mkdir -p "$STATE_DIR"

    ${syncMtlsScript}

    for f in ca.crt tls.crt tls.key; do
      if [ ! -f "$HOME/.config/openshell/gateways/openshell/mtls/$f" ]; then
        echo "error: missing mTLS client file $HOME/.config/openshell/gateways/openshell/mtls/$f" >&2
        ls -laR "$STATE_DIR/tls" >&2 || true
        exit 1
      fi
    done

    load_image_if_changed() {
      local ref="$1"
      local archive="$2"
      local stamp="$3"
      local current=""

      if [ -f "$stamp" ]; then
        current="$(cat "$stamp")"
      fi

      if [ "$current" != "$archive" ] || ! podman image exists "$ref"; then
        echo "Loading $ref into rootless Podman..." >&2
        podman load -i "$archive" >/dev/null
        printf '%s\n' "$archive" > "$stamp"
      fi
    }

    load_image_if_changed "${agentImageRef}" "${agentImage}" "$STATE_DIR/loaded-agent-image"
    load_image_if_changed "${agentKvmImageRef}" "${agentKvmImage}" "$STATE_DIR/loaded-agent-kvm-image"

    ready=false
    for _ in $(seq 1 60); do
      if openshell status >/dev/null 2>&1; then
        ready=true
        break
      fi
      sleep 1
    done

    if [ "$ready" != true ]; then
      echo "error: OpenShell gateway did not become ready in time:" >&2
      openshell status >&2 || true
      exit 1
    fi

    reconcile_template() {
      local name="$1"
      local image_ref="$2"
      local driver_config="$3"
      local stamp="$STATE_DIR/template-$name"
      local desired="$image_ref|$driver_config"
      local current=""

      if [ -f "$stamp" ]; then
        current="$(cat "$stamp")"
      fi

      if [ "$current" = "$desired" ] && openshell sandbox template get "$name" >/dev/null 2>&1; then
        return 0
      fi

      echo "Reconciling OpenShell sandbox template '$name'..." >&2
      openshell sandbox template delete "$name" >/dev/null 2>&1 || true

      if [ -n "$driver_config" ]; then
        openshell sandbox template create "$name" \
          --image "$image_ref" \
          --driver-config-json "$driver_config"
      else
        openshell sandbox template create "$name" \
          --image "$image_ref"
      fi

      printf '%s\n' "$desired" > "$stamp"
    }

    reconcile_template "agent" "${agentImageRef}" ""
    reconcile_template "agent-kvm" "${agentKvmImageRef}" '${kvmDriverConfigJson}'
  '';
in
{
  boot.kernelModules = [ "kvm-intel" ];

  users.users.gorgonzola5000.extraGroups = [ "kvm" ];

  environment.systemPackages = [
    openshellCli
    pkgs.curl
    pkgs.jq
  ];

  environment.etc = {
    "openshell/active_gateway".text = "openshell\n";
    "openshell/gateways/openshell/metadata.json".text = gatewayMetadataJson;
    "openshell/gateway.toml".text = gatewayToml;
    "openshell/policy.yaml".text = mkPolicyYaml false;
    "openshell/policy-kvm.yaml".text = mkPolicyYaml true;
    "containers/systemd/users/openshell-gateway.container".text = quadletUnit;
  };

  # Point the declarative system gateway's mTLS bundle to the runtime-generated
  # client certs so private keys never enter Git or /nix/store.
  systemd.tmpfiles.rules = [
    "L+ /etc/openshell/gateways/openshell/mtls - - - - ${configDir}/gateways/openshell/mtls"
  ];

  systemd.user.sockets.podman.wantedBy = [ "sockets.target" ];

  systemd.user.services.openshell-bootstrap = {
    description = "Bootstrap OpenShell OCI images and sandbox templates";
    requires = [ "podman.socket" "openshell-gateway.service" ];
    after = [ "podman.socket" "openshell-gateway.service" ];
    partOf = [ "openshell-gateway.service" ];
    wantedBy = [ "openshell-gateway.service" "default.target" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${openshellBootstrapScript}";
    };
  };
}
