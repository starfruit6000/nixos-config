{ pkgs, vmPackage, fencedVmPackage, defaultPolicyPath ? "/etc/agent-vm/policy.yaml" }:

let
  proxyPython = pkgs.python3.withPackages (ps: [ ps.pyyaml ]);
  fallbackPolicy = ./policy.yaml;
  proxyScript = ./egress-proxy.py;
in
pkgs.writeShellScriptBin "agent-vm" ''
  set -euo pipefail

  VM_BIN="${vmPackage}/bin/run-agent-vm-vm"
  FENCED_VM_BIN="${fencedVmPackage}/bin/run-agent-vm-vm"
  STATE_ROOT="''${XDG_STATE_HOME:-$HOME/.local/state}/agent-vm"
  SSH_KEY="$STATE_ROOT/id_ed25519"

  REPO_DIR="$PWD"
  SANDBOX_NAME=""
  EPHEMERAL=false
  RESET_DISK=false
  FENCED=false
  DETACH=false
  POLICY_PATH=""

  usage() {
    cat <<'EOF'
  Usage:
    agent-vm [OPTIONS] [-- COMMAND [ARGS...]]  Boot the desktop VM (Chrome window) and attach
                                               an interactive shell right in this terminal
    agent-vm connect [-- COMMAND [ARGS...]]    Open an additional shell in the running agent VM

  Options:
    --repo PATH      Host repository directory mounted read-write at /sandbox
                     (default: current working directory)
    --name NAME      Persistent VM disk name under ~/.local/state/agent-vm/<name>.qcow2
                     (default: repository directory name)
    --ephemeral      Use a temporary VM disk deleted on exit
    --reset          Delete the saved VM disk for --name before booting a fresh VM
    --fenced         Enable OpenShell-style default-deny egress proxy (127.0.0.1:3128)
    --policy PATH    Policy YAML for fenced mode (implies --fenced; compatible with
                     /etc/agent-vm/policy.yaml and /etc/openshell/policy.yaml)
    --detach         Boot the VM window in the background without attaching a shell
    -h, --help       Show usage and exit 0
  EOF
  }

  ensure_ssh_key() {
    mkdir -p "$STATE_ROOT"
    chmod 700 "$STATE_ROOT"
    if [ ! -f "$SSH_KEY" ] || [ ! -f "$SSH_KEY.pub" ]; then
      ${pkgs.openssh}/bin/ssh-keygen -q -t ed25519 -N "" -C "agent-vm-host" -f "$SSH_KEY"
    fi
    chmod 600 "$SSH_KEY"
    chmod 644 "$SSH_KEY.pub"
  }

  ssh_cmd() {
    ${pkgs.openssh}/bin/ssh \
      -F /dev/null \
      -i "$SSH_KEY" \
      -o IdentitiesOnly=yes \
      -o StrictHostKeyChecking=no \
      -o UserKnownHostsFile=/dev/null \
      -o LogLevel=ERROR \
      -o ConnectTimeout=2 \
      -p 2223 \
      "$@"
  }

  run_remote() {
    if [ "$#" -gt 0 ]; then
      local remote_cmd="cd /sandbox &&"
      local arg
      for arg in "$@"; do
        remote_cmd+=" $(printf '%q' "$arg")"
      done
      ssh_cmd -t sandbox@127.0.0.1 "zsh -lc $(printf '%q' "$remote_cmd")"
    else
      ssh_cmd -t sandbox@127.0.0.1
    fi
  }

  if [ "''${1:-}" = "connect" ]; then
    shift
    if [ "''${1:-}" = "--" ]; then
      shift
    fi
    ensure_ssh_key
    exec_args=()
    if [ "$#" -gt 0 ]; then
      remote_cmd="cd /sandbox &&"
      for arg in "$@"; do
        remote_cmd+=" $(printf '%q' "$arg")"
      done
      exec_args=(-t sandbox@127.0.0.1 "zsh -lc $(printf '%q' "$remote_cmd")")
    else
      exec_args=(-t sandbox@127.0.0.1)
    fi
    exec ${pkgs.openssh}/bin/ssh \
      -F /dev/null \
      -i "$SSH_KEY" \
      -o IdentitiesOnly=yes \
      -o StrictHostKeyChecking=no \
      -o UserKnownHostsFile=/dev/null \
      -o LogLevel=ERROR \
      -p 2223 \
      "''${exec_args[@]}"
  fi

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
      --ephemeral)
        EPHEMERAL=true
        shift
        ;;
      --reset)
        RESET_DISK=true
        shift
        ;;
      --fenced)
        FENCED=true
        shift
        ;;
      --policy)
        [ "$#" -ge 2 ] || { echo "error: --policy requires a path" >&2; exit 2; }
        POLICY_PATH="$2"
        FENCED=true
        shift 2
        ;;
      --detach)
        DETACH=true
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
        echo "error: unknown option '$1' (use '--' before a command to run inside the VM)" >&2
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
    echo "error: refusing to mount '$REPO_DIR' directly into the VM; pass a specific repository directory" >&2
    exit 1
  fi

  if [ -z "$SANDBOX_NAME" ]; then
    repo_base="$(basename "$REPO_DIR" | tr -cs 'a-zA-Z0-9-' '-' | tr '[:upper:]' '[:lower:]' | sed 's/^-//;s/-$//' | cut -c1-32 | sed 's/-$//')"
    SANDBOX_NAME="''${repo_base:-sandbox}"
  fi

  if [ ! -c /dev/kvm ] || [ ! -r /dev/kvm ] || [ ! -w /dev/kvm ]; then
    echo "warning: /dev/kvm is not accessible; QEMU may fall back to slow software emulation." >&2
  fi

  ensure_ssh_key
  LOG_FILE="$STATE_ROOT/$SANDBOX_NAME.log"

  VM_PID=""
  PROXY_PID=""
  TEMP_DIR=""
  cleanup() {
    if [ "$DETACH" = false ]; then
      if [ -n "$VM_PID" ] && kill -0 "$VM_PID" 2>/dev/null; then
        echo "[agent-vm] Shutting down VM..." >&2
        ssh_cmd -o BatchMode=yes sandbox@127.0.0.1 "sudo poweroff" >/dev/null 2>&1 || true
        for _ in $(seq 1 20); do
          kill -0 "$VM_PID" 2>/dev/null || break
          sleep 0.25
        done
        kill "$VM_PID" 2>/dev/null || true
        wait "$VM_PID" 2>/dev/null || true
      fi
      if [ -n "$PROXY_PID" ]; then
        kill "$PROXY_PID" 2>/dev/null || true
      fi
      if [ -n "$TEMP_DIR" ] && [ -d "$TEMP_DIR" ]; then
        rm -rf -- "$TEMP_DIR"
      fi
    fi
  }
  trap cleanup EXIT INT TERM

  if [ "$EPHEMERAL" = true ]; then
    TEMP_DIR="$(mktemp -d)"
    export NIX_DISK_IMAGE="$TEMP_DIR/agent-vm.qcow2"
  elif [ -z "''${NIX_DISK_IMAGE:-}" ]; then
    DISK_PATH="$STATE_ROOT/$SANDBOX_NAME.qcow2"
    if [ "$RESET_DISK" = true ] && [ -f "$DISK_PATH" ]; then
      echo "Removing saved VM disk: $DISK_PATH" >&2
      rm -f -- "$DISK_PATH"
    fi
    export NIX_DISK_IMAGE="$DISK_PATH"
  fi

  RUN_BIN="$VM_BIN"
  if [ "$FENCED" = true ]; then
    if [ -z "$POLICY_PATH" ]; then
      if [ -f "${defaultPolicyPath}" ]; then
        POLICY_PATH="${defaultPolicyPath}"
      else
        POLICY_PATH="${fallbackPolicy}"
      fi
    fi
    if [ ! -f "$POLICY_PATH" ]; then
      echo "error: policy file not found: $POLICY_PATH" >&2
      exit 1
    fi
    echo "[agent-vm] Starting host allowlist proxy on 127.0.0.1:3128 ($POLICY_PATH)" >&2
    ${proxyPython}/bin/python3 ${proxyScript} --policy "$POLICY_PATH" --port 3128 2>>"$LOG_FILE" &
    PROXY_PID=$!
    RUN_BIN="$FENCED_VM_BIN"
  fi

  export QEMU_OPTS="''${QEMU_OPTS:-} -virtfs local,path=$REPO_DIR,mount_tag=sandbox,security_model=none,id=sandbox -fw_cfg name=opt/agent-vm/authorized_keys,file=$SSH_KEY.pub"

  echo "[agent-vm] Workspace: $REPO_DIR -> /sandbox" >&2
  echo "[agent-vm] Disk:      $NIX_DISK_IMAGE" >&2
  echo "[agent-vm] VM logs:   $LOG_FILE" >&2
  echo "[agent-vm] Booting VM (Chrome window opens automatically)..." >&2

  "$RUN_BIN" >"$LOG_FILE" 2>&1 &
  VM_PID=$!

  # Wait for SSH inside the VM to come up
  READY=false
  sleep 2
  for _ in $(seq 1 60); do
    if ! kill -0 "$VM_PID" 2>/dev/null; then
      echo "error: VM exited during boot. Last log lines ($LOG_FILE):" >&2
      tail -n 30 "$LOG_FILE" >&2 || true
      exit 1
    fi
    if ssh_cmd -o BatchMode=yes sandbox@127.0.0.1 true >/dev/null 2>&1; then
      READY=true
      break
    fi
    sleep 2
  done

  if [ "$READY" != true ]; then
    echo "error: timed out waiting for VM SSH on 127.0.0.1:2223. Check $LOG_FILE" >&2
    exit 1
  fi

  MOUNTED=false
  for _ in $(seq 1 10); do
    if ssh_cmd -o BatchMode=yes sandbox@127.0.0.1 "grep -Eq '^sandbox /sandbox 9p ' /proc/mounts" >/dev/null 2>&1; then
      MOUNTED=true
      break
    fi
    sleep 0.5
  done

  if [ "$MOUNTED" != true ]; then
    echo "error: host workspace '$REPO_DIR' is not mounted at /sandbox inside the VM. Check $LOG_FILE" >&2
    exit 1
  fi

  if [ "$DETACH" = true ]; then
    echo "[agent-vm] VM is running (PID $VM_PID). Connect with: agent-vm connect" >&2
    exit 0
  fi

  echo "[agent-vm] Connected! (Extra terminals: 'agent-vm connect' | Exit shell to stop VM)" >&2
  set +e
  run_remote "$@"
  EXIT_CODE=$?
  set -e
  exit "$EXIT_CODE"
''
