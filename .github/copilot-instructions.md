# GitHub Copilot Instructions

Follow all repository rules, architecture conventions, security guardrails, and verification commands defined in [AGENTS.md](../AGENTS.md) and [.specify/memory/constitution.md](../.specify/memory/constitution.md).

## Pull Request & Issue Conventions

- Keep PRs scoped to a single issue and link it (`Closes #<n>`).
- Use [.github/PULL_REQUEST_TEMPLATE.md](PULL_REQUEST_TEMPLATE.md) and list affected targets plus exact validation commands run (explicitly calling out any check that could not be run in the environment).
- Never modify `secrets/secrets.enc.yaml` or commit plaintext credentials/tokens.
- If a PR changes hosts, VMs, modules, CI workflows, or `Makefile` targets, update [README.md](../README.md) and [AGENTS.md](../AGENTS.md) in the same PR.
- Do not create `CLAUDE.md`; keep shared agent instructions in `AGENTS.md`.

## Code Review Focus

Follow the path-scoped review rules in `.github/instructions/` (`nix.instructions.md`, `vm.instructions.md`, `scripts.instructions.md`) and prioritize catching:

- Plaintext secrets, tokens, or credentials entering Git or `/nix/store`.
- Weakened VM isolation (any `-virtfs`/`9p`/`virtiofs` host mounts, `AllowAgentForwarding yes`, or `ForwardAgent = true` for `dev-vm`).
- Duplicate ownership of the same config file between NixOS and Home Manager.
- Unrequested `flake.lock` changes or edits to `secrets/secrets.enc.yaml`.
- Missing `README.md` / `AGENTS.md` updates when hosts, VMs, modules, CI, or `Makefile` targets change.
