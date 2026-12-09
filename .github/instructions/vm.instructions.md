---
applyTo: "modules/dev-vm.nix"
---

# VM Configuration Review Guidelines

The development VM (`dev-vm.service` in `modules/dev-vm.nix`) is an always-on isolated Ubuntu 26.04 LTS QEMU VM with loopback-only SPICE (`127.0.0.1:5930`). Flag any change that weakens isolation:

- **Zero host filesystem sharing**: Never add `-virtfs`, `9p`, `virtiofs`, or host directory mounts to QEMU.
- **Loopback-only display & SSH**: Keep SPICE and SSH hostfwd bound strictly to `127.0.0.1` (never `0.0.0.0`).
- **No SSH agent forwarding or password auth**: Guest `sshd` must keep `AllowAgentForwarding no`, `PasswordAuthentication no`, `PermitRootLogin no`, and `X11Forwarding no`, and `home.nix` `Host dev-vm` must keep `ForwardAgent = false`.
- **Unprivileged host process**: Keep `dev-vm.service` running as the dedicated `dev-vm` system user with `ProtectHome = true` and `ProtectSystem = "strict"`.
- **No host credentials baked in**: Never copy host SSH private keys, SOPS keys, or GitHub tokens into the VM image or `cloud-init` config. Authentication inside the VM is handled manually by the user after SSHing in.
