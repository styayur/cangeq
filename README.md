# cangeq

**Windows Workstation Lifecycle Management** · Formerly Whinset

Check which source files still need a backup before reinstalling Windows 11. On a new PC, review software and developer tools, reuse verified installations and create missing folders on the drives you choose.

[Website](https://styayur.github.io/cangeq/) · [简体中文](README.zh-CN.md) · [Migration guide](docs/cangeq.md) · [Release notes](docs/releases/v2026.12.0-beta.3.md) · [Change history](CHANGELOG.md)

## Architecture · v2026.12.0-beta.3

On 2026-12-29 UTC the maintainer approved an experimental prerelease for this Beta alone with A2=BLOCKED. A disposable Windows 11 client was unavailable. Real GUI installation, retry and a fresh standard-user terminal still need testing. W1–W8 remain NOT RUN. [Issue #44](https://github.com/styayur/cangeq/issues/44) stays open. No Authenticode signature. StableEligible=false. Stable Latest stays at v2.6.0.

On the old PC, open a standard PowerShell in the extracted Beta 3 folder and run `.\cangeq-GUI.cmd -Capture`. Save your reviewed choices and keep their SHA-256 separately. On the new Windows 11 desktop, use the same release and run `.\cangeq-GUI.cmd -Restore`, import the profile, confirm the work volume and review folders. Software installation and environment changes need their own review. Select runtime setup for managed Node.js, npm verification, optional pnpm 12 and uv-managed Python. Check commands in a new standard PowerShell 7. The profile leaves personal files, unpublished source, WSL data and account recovery to your independent backups.

[Desktop workflow](docs/gui.md) · [Reinstall checklist](docs/day-of.md) · [Architecture notes](docs/releases/v2026.12.0-beta.3.md) · [Evidence](VALIDATION.md)

## Choose a version

| Download | When to use it | Windows archive |
| --- | --- | --- |
| [Whinset v2.6.0 · Stable](https://github.com/styayur/cangeq/releases/latest) | Recommended for daily use. Start with `Run.bat`. | `Whinset-v2.6.0.zip` |
| [cangeq v2026.12.0-beta.3 · Architecture](https://github.com/styayur/cangeq/releases/tag/v2026.12.0-beta.3) | Unsigned experimental Beta for profile transfer and reviewed runtime setup. A2=BLOCKED | `cangeq-v2026.12.0-beta.3-windows.zip` |
| [cangeq v2026.12.0-beta.2 · Stewardship](https://github.com/styayur/cangeq/releases/tag/v2026.12.0-beta.2) | Unsigned Beta for inspection, comparison and handoff. | `cangeq-v2026.12.0-beta.2-windows.zip` |
| [cangeq v2026.12.0-beta.1 · Genesis](https://github.com/styayur/cangeq/releases/tag/v2026.12.0-beta.1) | Try source preflight, the GUI and workspace layouts. | `cangeq-v2026.12.0-beta.1-windows.zip` |

Genesis is an **unsigned prerelease**. [Real deployment checks W1–W8](https://github.com/styayur/cangeq/issues/44) remain open. Compare the archive's SHA-256 with its entry in `SHA256SUMS.txt` before extracting it into a new folder. Keep the old version and back up your settings. [Verification instructions](docs/bootstrap.md)

## Stewardship · v2026.12.0-beta.2

For Stewardship, extract the ZIP and run `.\cangeq.ps1 inspect storage` or `.\cangeq-GUI.cmd -Steward` in standard PowerShell. Check [capacity](docs/inspect-storage.md), review [pending source and finished tasks](docs/projects-tasks.md) and [compare settings and prepare a handoff](docs/stewardship.md). Offline by default. No automatic deletion. Read the [day sheet](docs/day-of.md) and verify backups independently.

## Check your source before reinstalling

In the extracted Genesis folder, open PowerShell and replace the example project and ref with your own. Use a healthy local Git working tree and a recent Git for Windows.

```powershell
.\cangeq.ps1 version -Json
.\cangeq.ps1 source-preflight -Project 'D:\work\example' -TargetVersion refs/remotes/origin/main -Json
```

[Source preflight](docs/source-preflight.md) starts offline and leaves the project untouched. Read `Status`, `Issues` and `Evidence` even when the exit code is 0. A cached ref may be stale. Before erasing anything, restore the project independently, fetch external dependencies and test the build. Keep reports private.

## Start on a new PC

1. Finish Windows setup. For software deployment, prepare Windows PowerShell 5.1, WinGet 1.8 or later, internet access and a persistent non-system NTFS volume. Back up important files.
2. In `Run.bat`, press **2** to choose software, **3** for logs or **Q** to quit. Pressing Enter starts deployment of the current selection. For a preview in Genesis, run `.\cangeq.ps1 plan -Json`.
3. In Genesis, start `cangeq-GUI.cmd` as a standard user. To open this same deployment interface in Architecture Beta 3, run `.\cangeq-GUI.cmd -Classic`. Combine profiles, adjust individual packages and review locations, permissions and warnings. Importing a software preset changes only the selection. Confirm deployment and agreements when ready.
4. Approve machine-level work through UAC with the same account. Check actual verification results and local logs after installation.

<a id="软件在哪里数据在哪里"></a>

## Set up folders and storage

Open **Settings → Workspace** in Genesis or in Beta 3’s classic deployment interface. Pick a drive and role, edit the layout, preview it and confirm. This creates only missing directories and parents. Resolve conflicts or changed volume identities before retrying. Existing files stay in place. Optional archive media can stay offline. [Workspace examples](docs/workspace.md)

Software defaults to `D:\apps`, state to `D:\data\whinset` and caches to `D:\cache`. Software storage and folder layouts are configured separately. Both `whinset` and `cangeq` use the same settings and execution engine. Generate and review a fresh plan after upgrading. Old run records remain available for inspection.

<a id="风险与适用边界"></a>

## Before deployment

Ordinary `apply` accepts agreements and starts installation. Use `plan` or `apply -PlanOnly` for a preview. Third-party installers may change services, startup entries, the registry or PATH and may write to the system drive. There is no universal rollback. cangeq never automatically uninstalls software, deletes user files or forces restarts. Inspect paths and inventory before sharing logs or snapshots.

[GUI](docs/gui.md) · [CLI](docs/cli.md) · [Configuration](docs/configuration.md) · [Recovery](docs/recovery.md) · [Architecture](docs/script-boundaries.md) · [Automation](docs/agent-automation.md) · [Security model](docs/security-model.md) · [Validation](VALIDATION.md) · [Earlier releases](https://github.com/styayur/cangeq/releases)

[MIT](LICENSE) © 2026 styayur. Third-party software retains its own licenses. No third-party installers are bundled.
