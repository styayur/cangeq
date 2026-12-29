# Security Policy

## Supported version

Security fixes target the current `main` branch. Stable Latest is `v2.6.0`. Architecture v2026.12.0-beta.3 (A2 blocked), Stewardship v2026.12.0-beta.2, Genesis v2026.12.0-beta.1 and Whinset 3.x are unsigned prereleases. [W1–W8](https://github.com/styayur/cangeq/issues/44) remain outstanding. Historical assets remain immutable.

## Architecture profiles

Treat all local reports, paths, version hints, checksums and project identities as private. Capture reads bounded registry and filesystem metadata. The portable JSON holds only catalog choices, version hints, relative folder preferences and manual categories. Store its payload digest separately. A matching internal checksum alone cannot authenticate an untrusted document. No credentials, previous approvals, installer switches, shell commands, remote URLs or volume bindings are accepted from the profile.

Use the profile-only viewer for offline review. Select known healthy media independently. A private observation process may restrict drive letters to previously established device and volume proofs with `CANGEQ_ACCESS_BINDINGS`. Missing, ambiguous or changed proofs fail closed. This is process-level confinement. Never use drive letters alone as proof of physical independence. Keep unsafe devices disconnected from any fresh setup. Profiles and handoff reports never establish permission to erase data.

## Report privately

Do not open a public issue for a vulnerability. Use GitHub private vulnerability reporting:

https://github.com/styayur/cangeq/security/advisories/new

Include the affected version, Windows/PowerShell/WinGet versions, exact command, configuration, impact, and a minimal reproduction. Sanitize machine names, usernames, local paths, tokens, tenant information and private package inventories.

## Security-sensitive areas

This project can install packages and, when explicitly requested, enable Windows features, modify user/machine environment values, configure WSL/Docker and execute installer/vendor tooling. Reports about command injection, plan tampering, path traversal, plan/nonce substitution, catalog substitution, checksum bypass, unsafe state handling, unintended system modification or UAC orchestration defects are in scope.

## Private observation and handoff

Stewardship runs before session startup. Inspect only authorized local directories. Use long paths outside junctions, shared write locations and synchronizing folders. Keep the selected roots and report parents stable while working. Changes during a scan can invalidate results. Inventory, task ledgers, snapshots and handoff files are sensitive plaintext. Use an access-restricted destination and retain an independently trusted digest. Never put secrets into notes. The checksum detects corruption and cannot identify the author. Imported observations cannot authorize elevation or deployment. Explicit project verification sends authorized public identifiers, refs and resolved commit IDs to GitHub. See [limits](docs/stewardship.md).

## Operating boundary

- `plan` writes a session log but creates no installation run state and requests no UAC. WinGet inventory is read-only; WinGet may refresh local source metadata.
- Ordinary `apply` starts execution and accepts agreements, including when the optional `-AcceptAgreements` flag is omitted. This is the existing behavior of both command names. Use `plan` or `apply -PlanOnly` for preview. Reviewed core `apply -ExpectedReviewHash` requires explicit `-AcceptAgreements` and a fresh match. The GUI passes both after confirmation.
- `source-preflight` runs offline unless `-Online -Repository owner/name` is explicit. It skips installer initialization, elevation and session logs. Only `-OutputPath` requests a new report. Keep paths and project data private.
- User-level operations stay in the current user process.
- Elevated operations are allowlisted and reconstructed from the installed catalog by the elevated worker. The worker does not execute arbitrary plan-provided PowerShell.
- UAC uses normal Windows elevation. There is no UAC bypass or encoded command path.
- Declining UAC records `ElevationDenied`, starts no elevated worker, and exits 4.
- The `beatwin.txt` release asset pins its matching archive by SHA-256. The historical copy in the source tree targets an older release. Check the downloaded asset against the release checksum list before use.
- No automatic rollback is claimed.

Use a disposable Windows 11 VM when validating risky changes and preserve logs before cleaning up.
