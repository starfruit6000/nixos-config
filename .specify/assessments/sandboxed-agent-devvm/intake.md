# Idea Intake: Sandboxed Devcontainer/DevVM for Coding Agents

- **Slug**: sandboxed-agent-devvm
- **Created**: 2026-11-23
- **Source**: pasted text
- **Type**: new-capability

## Idea (as captured)

> create a devcontainer/devvm which i can run from some directory on my nixos host and it shares this directory with the host and i can use coding agents securely without leaking secrets because they don't have access to the whole filesystem

## Restated

Provide a devcontainer or development VM that can be launched from a chosen directory on a NixOS host, mounting only that directory into the isolated environment. The goal is to run coding agents against a project while preventing them from accessing the rest of the host filesystem and leaking host secrets.

## Origin & Context

- **Raised by**: Repository owner / NixOS host user
- **Trigger**: [NEEDS CLARIFICATION: What specific incident, workflow friction, or agent adoption prompted the need for filesystem-isolated agent execution?]

## First-Glance Unknowns

- [NEEDS CLARIFICATION: What threat model and isolation boundary are required (e.g., container vs. VM/microVM, accidental secret reads vs. adversarial/prompt-injected agent behavior, network access/exfiltration)?]
- [NEEDS CLARIFICATION: Which coding agents and development toolchains need to run inside the environment, and how should required credentials (e.g., LLM API keys, git signing/push access) be provisioned without exposing other host secrets?]
- [NEEDS CLARIFICATION: What host secrets and paths must be protected, and how should secrets that might exist inside the shared project directory itself (e.g., `.env` files) be treated?]
- [NEEDS CLARIFICATION: What is the expected invocation UX and lifecycle (e.g., CLI entrypoint from any directory, concurrent instances, persistence of caches/packages, Nix store or flake integration)?]
- [NEEDS CLARIFICATION: What NixOS host capabilities and constraints apply (e.g., KVM availability, existing container/VM tooling, target NixOS host configurations in this repo)?]
