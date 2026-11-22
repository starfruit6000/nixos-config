# Interface contract: personal dotfiles installation

**Caller:** GitHub Codespaces invokes executable `./install.sh` from the personal
dotfiles clone; the developer may invoke the same script by absolute path to retry.
No arguments, interactive prompts, project checkout writes, or administrator privileges.
The caller supplies the project user's normal environment. The clone must be readable
and home writable. GitHub selects the revision; the installer does not update it.

**Git boundary:** A readable export without `.git` is sufficient. Neither the entry
point nor its helpers invoke Git for checkout discovery, profile identity, config edits,
version probes, verification, recovery or retry. Resolve `git` by PATH lookup only;
if missing, stage it from verified package artifacts just like another user tool. No
package acquisition or install hook may require Git. Apply the supplied files on every run.
Check the selected Git executable path, owned config bytes and include placement
during setup. No version or package metadata is needed for a project Git. Report
“Git config installed” on success. Effective Git values and local override precedence are
checked with Git in the post-install acceptance trial.

**Separate freshness command:** Register the source-bound launcher and, when safe,
the deferred startup request per [freshness.md](freshness.md). Do not invoke the
verifier during installation, recovery, retry, or installer-launched shell probes.
Arm the request after activation verification. A manual-only startup configuration
or unverifiable exported source does not invalidate a successfully applied profile.

**Preflight:** Resolve the script location and validate the interactive user, home, and
ownership of any recovery journal before recovery writes. Refuse recovery if these checks
fail. After recovery, rediscover project commands and plan all config destinations.
Require a matching x86-64 GNU/Linux lock only for a missing command. Report the missing
command and platform if provisioning is unsupported. For an incompatible existing non-Git command,
report incomplete setup with the command and setting; do not substitute a fallback.
Preserve existing project tool paths and
versions. Merge via documented include mechanisms where possible (including an existing
Git configuration and credential helpers); never replace unmanaged contents. If no safe
integration exists, report the exact conflict. Do not silently treat a skipped tool as ready.

**Publish:** Activate all four sets of shared preferences. Expose verified fallback
commands individually via a user bin directory visible to a newly opened terminal; prefer
an existing writable PATH entry outside the checkout. If needed, register the user bin
directory through a supported user startup include without changing the login shell.
Do not expose a package prefix's whole `bin` directory. Test common image-provided shell
startup files, not just empty homes. Keep shell startup offline and usable on failure.

**Results:** Exit zero only after successful activation or a verified no-op. Otherwise
exit nonzero, print the failing stage, relevant path or tool, and a concrete retry action
to stderr for Codespaces' setup log. Never print secrets. Preserve unmanaged files and
restore the last usable state if publishing fails. Repeated success must not produce
duplicate entries, and an interrupted run must be recoverable by rerunning the script.
