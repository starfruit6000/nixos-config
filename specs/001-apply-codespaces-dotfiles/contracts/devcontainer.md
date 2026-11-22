# Interface contract: default repository workspace

**Entry point:** Open this repository's default `.devcontainer/devcontainer.json`
in a supported local Dev Container client or create a GitHub Codespace for the
repository without choosing a separate profile. The descriptor references an
unmodified base image and launches as a non-root interactive user.

**Availability:** After opted-in setup, `opencode --version` identifies the
installed release and `opencode` opens the terminal UI without any host device,
host-only secret, or provider credentials. Sending a model request is not part
of the launch contract. The image need not supply all four portable-profile tools.
On opt-in, `install.sh` preserves available commands and provisions missing
ones, including pinned OpenCode for this repository's workspace only.

For the hosted workspace, require `CODESPACES=true` and
`GITHUB_REPOSITORY=starfruit6000/nixos-config` from the
[Codespaces environment](https://docs.github.com/en/codespaces/developing-in-a-codespace/default-environment-variables-for-your-codespace).
Verify these non-secret values during the opted-in installer invocation. A fork,
an unrelated project, or a hosted invocation without a match keeps the normal
four-tool path; do not use the personal clone location as a substitute.

| Launch | Personalization |
|---|---|
| Local, fresh home | Not applied until the user runs `./install.sh` from the project checkout. Open a fresh terminal to verify settings. |
| Fresh Codespace, opted out | Base terminal only; the repository installs neither the profile nor OpenCode. |
| Fresh Codespace, opted in to this repository | Codespaces invokes the [existing installer](install.md) from its selected personal source. Apply the portable profile once without an extra command or project checkout writes. |

No image layer, environment default, or lifecycle hook may apply the portable
preferences. The default adds no optional development tooling or Features.
`dotfiles-check` is not a prerequisite. Neither optional provider
setup nor validation of unrelated projects is part of workspace launch.
