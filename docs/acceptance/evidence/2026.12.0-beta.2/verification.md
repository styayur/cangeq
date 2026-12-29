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
