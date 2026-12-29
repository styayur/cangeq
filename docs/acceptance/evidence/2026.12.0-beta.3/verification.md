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

## Pre-merge checks

These are commit-specific results. Consult [PR 56](https://github.com/styayur/cangeq/pull/56) for the final head. Repeat checks on the exact merge tree before tagging. The public prerelease is blocked on A2. The website continues to serve the previous Beta download until a new public package can be verified.

- **P1, P2, B1, C1, G1, O1, R1, R2 and A1** · [Windows PowerShell 5.1](https://github.com/styayur/cangeq/actions/runs/52549016310/job/162586150813) and [PowerShell 7](https://github.com/styayur/cangeq/actions/runs/52549016310/job/162586150476) on 556b847 passed legacy 30, engine 29, contract 17, GUI 35, hardening 27, security 23, reliability 18, Architecture 51, projects 34, Stewardship GUI 108 and inspected 37/38 respectively. No suite failures. Long path creation in the 5.1 inspection suite remained NOT RUN. Separate fixtures cover workspace, configuration, source recovery, changed volume identity, simulated evidence age and ordered T0–Day30. No claim of real elapsed time.
- **S1, G2 and Z1** · [Static analysis](https://github.com/styayur/cangeq/actions/runs/52549016310/job/162586150666) passed including PSScriptAnalyzer 1.25.0 Error checks and cycle detection. Browser fixtures completed 45 checks with no console errors. The [repeatable archive job](https://github.com/styayur/cangeq/actions/runs/52549016310/job/162586150681) exercised capture, preview and refresh from the extracted ZIP with minimal PATH. The [required Nushell job](https://github.com/styayur/cangeq/actions/runs/52549852987/job/162589040285) on 3f9366a passed all 41 checks including Git Bash, CMD and both PowerShell engines.
- **A4 and A2** · [Synthetic export](https://github.com/styayur/cangeq/actions/runs/52549852987/job/162589041026) and [import without checkout](https://github.com/styayur/cangeq/actions/runs/52549852987/job/162589288595) on 3f9366a used independent hosted Microsoft Windows Server 2025 Datacenter instances. The second received the ZIP, checksum and synthetic JSON. PowerShell 5.1.26100.34029 processed four automated WPF button events through directory creation, seven through repeat preview and software review, 13 folders, 23,649 ms total. A routed event does not measure physical clicks. The client check correctly stopped software execution. Real GUI deployment, same-account UAC and a fresh normal-user workstation terminal remain untested. Preserve the client requirement.
- **A5** · [Component job](https://github.com/styayur/cangeq/actions/runs/52549852987/job/162589040786) installed and rechecked Notepad3. Git staging, an isolated Python environment and a small Node build used hosted preinstalled tools. Account sign-in, a new Windows client and third-party workflow recovery remain unverified.
- **A6** · [Large Git batch](https://github.com/styayur/cangeq/actions/runs/52549852987/job/162589040914) inspected 96 synthetic targets, 94 groups including unavailable input, covering two batches and a linked worktree across volumes. Setup and inspection took 67,484 ms. Branch, stash, squash, LFS pointer, gitlink and missing input tests used local Git. Rate limiting and HTTP responses were simulated.

The initial transfer uncovered control visibility and absent review hash handling. Both were fixed and [retested](https://github.com/styayur/cangeq/actions/runs/52547344263). W1–W8 remain NOT RUN under their original conditions. No Authenticode signing. StableEligible remains false.

## Main branch verification · 71160c8

[PR 56](https://github.com/styayur/cangeq/pull/56) merged the tested f2ba7c1 tree unchanged. [Main regression](https://github.com/styayur/cangeq/actions/runs/52551788337), [CodeQL](https://github.com/styayur/cangeq/actions/runs/52551785354), [Pages deployment](https://github.com/styayur/cangeq/actions/runs/52551784447) and [disposable integration](https://github.com/styayur/cangeq/actions/runs/52551974897) passed. Each engine passed 64 Architecture assertions. The transfer now introduces a real directory change between preview and creation, rejects stale authorization, then successfully retries. The normal path through software review took 26,893 ms on this runner. Full client installation remains blocked at A2.

The [hosted capacity rerun](https://github.com/styayur/cangeq/actions/runs/52551974897/job/162596413045) counted the expected real files and logical bytes. The same machine class and one directory per fixture were used.

| Files | Scan ms | Files/s | Peak bytes | Entries at cancel | Return ms |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 10,000 | 144 | 69,444.4 | 296,468,480 | 579 | 4 |
| 100,000 | 1,400 | 71,428.6 | 316,035,072 | 962 | 2 |
| 1,000,000 | 15,890 | 62,932.7 | 332,845,056 | 442 | 1 |

The [live browser](https://github.com/styayur/cangeq/actions/runs/52551974897/job/162596413097) reported 51 checks and zero console errors. Separate anonymous HTTP checks confirmed all 24 external destinations, the WPF image and the three historical ZIP checksums. Independent Windows PowerShell 5.1 and PowerShell 7 builds of 71160c8 from a clean clone matched the three `LocalBundle` files. No public Architecture binary or tag is claimed.

## 2026-12-29 UTC · Maintainer decision B

2026-12-29 UTC，维护者仅批准此实验性 Beta 在 A2=BLOCKED 时公开预发布。缺少可丢弃的 Windows 11 客户端，真实 GUI 安装、失败重试和新普通终端仍待验收。W1–W8 为 NOT RUN。[问题 #44](https://github.com/styayur/cangeq/issues/44) 保持开放。未获 Authenticode 签名。StableEligible=false，稳定 Latest 仍为 v2.6.0。

On 2026-12-29 UTC the maintainer approved an experimental prerelease for this Beta alone with A2=BLOCKED. A disposable Windows 11 client was unavailable. Real GUI installation, retry and a fresh standard-user terminal still need testing. W1–W8 remain NOT RUN. [Issue #44](https://github.com/styayur/cangeq/issues/44) stays open. No Authenticode signature. StableEligible=false. Stable Latest stays at v2.6.0.

This decision supersedes the earlier A2 release hold above for v2026.12.0-beta.3 only. It changes no test result or evidence path. The hosted component, cross-runner WPF and offscreen tests cannot establish Windows 11 client acceptance. Client, directory, review, same-account elevation, release provenance and stable publication checks still apply. A known installation failure, privacy leak or data loss risk remains a blocker. No permission to erase data follows from publication.

### Runtime component checks

The [first component run](https://github.com/styayur/cangeq/actions/runs/52568246873/job/162653160921) exposed a directory-only check on the existing pnpm executable. The [rerun at e549dcd](https://github.com/styayur/cangeq/actions/runs/52568819629/job/162655159661) installed fnm and uv via WinGet and verified managed Node 24, bundled npm 11.21.3, pnpm 12.31.0 and Python 3.13. The second run reused the installations with identical user PATH. A changed digest was refused. Ambient machine PATH selected preinstalled Node 22 and Python 3.12. Separate user-first component checks passed a venv and a pnpm build. This was an elevated hosted Server, with Git, gh, pwsh and .NET SDKs already present and no Codex CLI. It does not close A2.

[Two-instance WPF transfer](https://github.com/styayur/cangeq/actions/runs/52568819629/job/162655440772) included a preference-bearing profile and an earlier profile without runtime preferences. Physical clicks, same-user UAC, licensing, sign-in and reboot were not exercised.

## Published Architecture · 2026-12-29 UTC

[PR 58](https://github.com/styayur/cangeq/pull/58) at dd6f273 and main 5f134a2 share tree 59582e055fb88d377f2130196e172b6e649c5e27. The [Windows regression suites](https://github.com/styayur/cangeq/actions/runs/52570582855), [CodeQL](https://github.com/styayur/cangeq/actions/runs/52570582644) and [disposable integration](https://github.com/styayur/cangeq/actions/runs/52570645389) passed on main. The one-million-file scan took 12,391 ms. Transfer used four routed button events through folder creation and seven through software review. Server refused client deployment. Managed runtime tests distinguish machine PATH from a user-first component process.

[Release run 52571457146](https://github.com/styayur/cangeq/actions/runs/52571457146) produced the [unsigned Architecture prerelease](https://github.com/styayur/cangeq/releases/tag/v2026.12.0-beta.3) at 17:16:24 UTC. Anonymous downloads matched the four CI files and independent Windows PowerShell 5.1 and PowerShell 7 rebuilds from a separate clone of the tag. GitHub attestations verified all four subjects against release.yml, refs/tags/v2026.12.0-beta.3 and 5f134a2a2070114210bb4e277ae2429d714f6cd3. Windows ZIP SHA-256 is `034779aa999c956b60da418150ba624e6d3ef9e72aa68ff0a5adf770ca1f9ff8`. [Fresh public ZIP](https://github.com/styayur/cangeq/actions/runs/52571457146/job/162669176457) passed offline transfer, CLI checks and startup and close for all four WPF modes. No interactive installation. A2 remains BLOCKED and StableEligible=false. Whinset v2.6.0 remains Latest.
