# Architecture verification

The starting main revision cf04c10 passed a [fresh regression run](https://github.com/styayur/cangeq/actions/runs/52542335525). The first access and handoff changes at 36400b0 passed [both PowerShell engines](https://github.com/styayur/cangeq/actions/runs/52543528066). These results cover those revisions only.

### Capacity measurements

[Disposable Windows job](https://github.com/styayur/cangeq/actions/runs/52543519671/job/162567186232) on 36400b0, build 26100, 4 logical processors, PowerShell 7.6.11. One directory per independent fixture with real six-byte files. Counts and logical sizes matched. Measurements cover scanning. Peak process memory includes PowerShell. Cancellation was measured on a separate walk.

| Files | Scan ms | Files/s | Peak bytes | Entries at cancel | Return ms |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 10,000 | 199 | 50,251.3 | 227,233,792 | 914 | 3 |
| 100,000 | 1,943 | 51,466.8 | 247,840,768 | 665 | 1 |
| 1,000,000 | 20,870 | 47,915.7 | 265,695,232 | 599 | 1 |

[Real Notepad3 component job](https://github.com/styayur/cangeq/actions/runs/52543519671/job/162567185461) passed the fresh install and second detection. This job runs independently of the WPF Start action. Windows Server is outside the supported Windows 11 provisioning contract.

### Evidence limits

Run-Architecture.ps1 checks portable imports, unsupported content, independent hashes, volume replacements, folder and package linkage, a synthetic 96-target aggregation and offscreen WPF interactions. It renders at 1, 1.25, 1.5 and 2 times the logical size. Physical displays, interactive UAC and clean Windows 11 provisioning remain open. Do not infer real waiting periods from simulated checkpoint dates. No personal inventory belongs in this record.

See [issue 44](https://github.com/styayur/cangeq/issues/44) and the [acceptance matrix](../../windows-v2026.12.0-beta.3.json).
