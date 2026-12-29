# Stewardship · verification map

| Scope | ZIP entry | Regression | Evidence to check |
| --- | --- | --- | --- |
| P0 offline inventory | inspect, snapshot | Run-StewardInspect, Run-StewardReview | coverage, process and persistent PATH, file boundary |
| P1 capacity | capacity scan, budget, compare | Run-StewardInspect | logical vs allocated bytes, overlap, cancellation, measured load |
| P2 project recovery | projects discover, inspect, verify, recovery-plan | Run-StewardProjects | targets, working trees, missing inputs, remote gaps |
| P3 task lifecycle | tasks register, list, preview, advance | Run-StewardProjects | shared use, retained changes, evidence expiry |
| P4 configuration | diff, reconcile plan | Run-StewardReview | ordered PATH, versions, exception expiry, comparability |
| P5 rehearsal | handoff impact, export, import, record, report | Run-StewardReview | synthetic old/new roots, tampering, changed drive, T0–T7 |
| Desktop and web | cangeq-GUI.cmd -Steward, index.html | Run-StewardGui, website.cjs | WPF interaction and browser navigation |
| Bundle | scripts/Build-Release.ps1 | Verify-CalVerBundle.py, Run-StewardBundle | deterministic ZIP and extracted entry points |

Use the exact commit's Windows jobs in [regression CI](https://github.com/styayur/cangeq/actions/workflows/test.yml), [isolated package CI](https://github.com/styayur/cangeq/actions/workflows/disposable-integration.yml) and [release](https://github.com/styayur/cangeq/actions/workflows/release.yml). Keep synthetic evidence separate from physical acceptance. See [#44](https://github.com/styayur/cangeq/issues/44).

## Candidate evidence · 2026-12-29 UTC

The [first full native run](https://github.com/styayur/cangeq/actions/runs/52522277097) tested 19a07eba03bd32065b48c3db98b17a0cef1c1d1e in [PR 54](https://github.com/styayur/cangeq/pull/54). See the final head on that PR for the additional boundary tests and consult the release workflow for the tagged build. Counts below are from that first run unless explicitly marked local. Counts from repeated builds must not be added as independent tests.

- P1 / P2 / B1 / C1 · Windows PowerShell 5.1 and PowerShell 7 each passed the legacy (30), Whinset (29), contract (17), GUI (35), hardening (27), security, reliability, workspace, CalVer (59 assertions and six sequences), alias and source suites. The separate Windows shell job passed 33 checks including CMD and Git Bash. Nushell was unavailable.
- S1 · Metadata job passed parsing, PSScriptAnalyzer 1.25.0 Error checks, catalog cycles and completion. [CodeQL](https://github.com/styayur/cangeq/actions/runs/52522273327) completed successfully.
- O1 · Initial hosted inspection and capacity suites passed 31 checks on 5.1 and 32 on 7. Synthetic file hashes and contents were preserved. Live inventory stayed on the disposable runner. Additional guards in the final tree measure user and machine environment, startup registration, managed files, direct child events and sampled socket counts. Sampling cannot exclude all transient system activity.
- R1 · Both engines passed 29 initial project and task checks, including offline Git fixtures and deterministic archive and rate-limit responses. An independent public Genesis clone matched the anonymously retrieved archive. A separate anonymous API ref request was rate-limited and remained undetermined. No user repository inventory was used.
- R2 · Each engine passed 36 initial drift and handoff checks using two synthetic roots. The local revision added identity, input and output boundary controls (41 per engine). Transfer, corruption detection, absent old root, missing or replaced volumes, T0 to T7, Day7 and Day30 are simulated. No real reinstall.
- G1 / G2 · WPF controls and offscreen rendering passed 102 initial assertions per engine and 8 site consistency checks. The local revision passed 108 WPF checks plus 8 site assertions per engine. Local Chrome passed 36 checks on the project subpath with no console errors. Synthetic content only.
- Z1 · The reproducibility job compared two Windows builds and validated the extracted ZIP. The local two-engine rehearsal ran a pending project, a completed project and an unresolved task through budget and handoff review. [Disposable integration](https://github.com/styayur/cangeq/actions/runs/52522277075) separately exercised a real fresh Notepad3 operation and repeated detection.

### Bounded scan measurement

Local Run-StewardInspect.ps1 -StressEntries 10000 generated ten thousand six-byte files on a healthy Windows volume. The stopwatch covers the warmed metadata walk. Peak working set includes the host, tests and compilation. Cancellation elapsed time covers a separate scan from request to partial result.

| Engine | Files | Bytes | Scan ms | Peak process bytes | Entries at cancellation | Return ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Windows PowerShell 5.1 | 10000 | 60000 | 383 | 155598848 | 225 | 6 |
| PowerShell 7.7 | 10000 | 60000 | 363 | 207962112 | 210 | 6 |

Long path fixture creation ran only on PowerShell 7. No million-entry performance claim. W1–W8 are NOT RUN. The separate package component test cannot establish a GUI installation, interactive UAC, Windows 11 clean machine acceptance or real recovery.

### Extended evidence

[Extended run 52523176812](https://github.com/styayur/cangeq/actions/runs/52523176812) on 3d4c869 completed the following before the newly included reconciliation suite leaked the negative fixture's exit code. The job failed even after 30 successful assertions. The fix checks the failure count and minimum 30 passes, then returns the suite exit code. Use the subsequent full run for the downstream hardening result.

| Hosted Windows fixture | 5.1 | 7 |
| --- | ---: | ---: |
| Inventory, capacity and guards | 37 | 38 |
| Projects and tasks, including revocation | 33 | 33 |
| Drift and handoff | 41 | 41 |
| Stewardship WPF controls | 108 | 108 |
| Site identity | 8 | 8 |
| Genesis plan / storage / workflow | 23 / 42 / 99 | 23 / 42 / 99 |
| Setup / fresh setup | 41 / 15 | 41 / 15 |

The child event observer detected its positive control. Neither engine launched a direct child during the measured inspect operation. No increase was seen in process-owned socket counts across eight samples on 5.1 and six on 7. Managed settings, output directory entries, PATH, selected overrides and Run/RunOnce values matched. This measures product behavior within a defined scope. No claim about whole-system writes or packet-level silence. The isolated Ubuntu job passed 14 guard and 7 runtime checks. Five native uv cases were NOT RUN because the runner had no uv.
