---
applyTo: "vm/**"
---

# VM Configuration Review Guidelines

The development VM is an isolated Ubuntu LTS Lima VM. Flag any change that weakens isolation:

- **Zero host filesystem sharing**: `mounts` **must** remain empty (`mounts: []`). Reject any addition of host directory mounts (9p, virtiofs, reverse-sshfs, or home mounts).
- **No SSH agent forwarding**: `ssh.forwardAgent` **must** remain `false` so host SSH keys (`~/.ssh/id_ed25519`) are never exposed to the guest.
- **No host credentials baked in**: Never copy host SSH private keys, SOPS keys, or GitHub tokens into the VM image or provisioning scripts. Authentication inside the VM is handled manually by the user after SSHing in.
- **Schema validity**: Ensure changes pass `limactl validate`.
