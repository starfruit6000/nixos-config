# GitHub Copilot Instructions

Follow all repository rules, architecture conventions, security guardrails, and verification commands defined in [AGENTS.md](../AGENTS.md) and [.specify/memory/constitution.md](../.specify/memory/constitution.md).

## Pull Request & Issue Conventions

- Keep PRs scoped to a single issue and link it (`Closes #<n>`).
- In the PR description, list:
  - Affected targets (`t14gen3`, `dotfiles` / Codespaces, VM, CI, docs).
  - Exact validation commands run and their results (explicitly call out any check that could not be run in the environment).
- Never modify `secrets/secrets.enc.yaml` or commit plaintext credentials/tokens.
- If a PR changes hosts, VMs, modules, CI workflows, or `just` recipes, update [README.md](../README.md) and [AGENTS.md](../AGENTS.md) in the same PR.
- Do not create `CLAUDE.md`; keep shared agent instructions in `AGENTS.md`.
