---
applyTo: "**/*.sh"
---

# Shell Script Review Guidelines

When editing or reviewing shell scripts (`install.sh` and `scripts/**`):

- **Strict mode & quoting**: Ensure `set -eu` (for POSIX `#!/bin/sh`) or `set -euo pipefail` (for `#!/usr/bin/env bash`), quote variable expansions, and clean up temporary files/VMs in `EXIT` traps.
- **POSIX compatibility**: Preserve strict POSIX `sh` syntax in scripts with `#!/bin/sh` (especially `install.sh` and `scripts/codespaces/`). Do not introduce bashisms (`[[`, arrays, `local` where avoidable, `pipefail`) into `#!/bin/sh` scripts.
- **Idempotency**: Bootstrap and verification scripts must succeed cleanly when run multiple times.
- **Linting**: Flag `shellcheck` issues and verify scripts remain safe when run as a non-root user.
