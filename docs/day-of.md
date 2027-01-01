# 重装当天操作单

## Architecture Beta 3 · 方案恢复

2026-12-29 UTC，维护者仅批准此实验性 Beta 在 A2=BLOCKED 时公开预发布。缺少可丢弃的 Windows 11 客户端，真实 GUI 安装、失败重试和新普通终端仍待验收。W1–W8 为 NOT RUN。[问题 #44](https://github.com/styayur/cangeq/issues/44) 保持开放。未获 Authenticode 签名。StableEligible=false，稳定 Latest 仍为 v2.6.0。

1. 旧机核实来源和摘要，完整解压，在解压目录用普通 PowerShell 运行 `.\cangeq-GUI.cmd -Capture`。采集或刷新，审阅并另存方案。单独记下 SHA-256。备好工具原包、方案、可靠的离线网络和存储驱动、账号恢复方式。
2. 暂停编辑，独立备份并读回个人文件、待发源码、WSL、数据库、授权及必要输入。只重装系统卷也要核对重定向和跨卷依赖。整个物理设备重分区会影响同盘所有卷。人工逐项复核下列 G0–G5 与所有阻断原因。
3. 新机先重新核验工具与方案。在同版解压目录用普通 PowerShell 运行 `.\cangeq-GUI.cmd -Restore`，选择方案，刷新并核对工作卷，审阅并单独确认目录。断网时可看方案和人工清单。盘符相同不能证明卷相同。
4. 在确认的新机核对软件、WinGet、网络、权限和配置。确认协议后再执行。缺可选项先取消对应选择。完成后从新普通终端检查编辑器、Git、运行时和小工程，按 T1–T7、Day7、Day30 复查。拒绝授权或失败后保留原件并重新审阅。[步骤](gui.md) · [重试](recovery.md)

## Stewardship Beta · 观察与交接

**本人操作。清单没有备份效力。任何一项证据不足都先停下，保留旧盘与原件。** 只访问已核实的卷。仅检查无需管理员、Git、WinGet 或联网。不要从 `Run.bat`、`apply` 或引导脚本开始。

**① 先核验工具。** 从 [v2026.12.0-beta.2](https://github.com/styayur/cangeq/releases/tag/v2026.12.0-beta.2) 取 Windows ZIP 和 SHA256SUMS.txt。在健康本地目录打开普通 Windows PowerShell 5.1 或 7，逐段执行。未签名，另核对发行来源。策略阻止时停止，勿降低系统安全策略。

```powershell
$zip = 'cangeq-v2026.12.0-beta.2-windows.zip'
$hash = (Get-FileHash -LiteralPath $zip -Algorithm SHA256 -ErrorAction Stop).Hash.ToLowerInvariant()
if ((Get-Content .\SHA256SUMS.txt -ErrorAction Stop) -cnotcontains "$hash  $zip") { throw 'STOP' }
if (Test-Path .\Stewardship) { throw 'Use a new folder' }
Expand-Archive -LiteralPath $zip -DestinationPath .\Stewardship -ErrorAction Stop
Set-Location .\Stewardship
.\cangeq.ps1 inspect storage
```

**② 旧机。** 选健康独立介质上已建、仅本人能访问的空目录代替下面示例 `F:\Transfer`，放在被查范围之外。先认物理盘、分区和卷，同盘 D 不能充当脱机备份。暂停编辑并留存最后的 T0。只对明确授权的目录运行项目检查，缺 Git 留作未测。按[手册](stewardship.md)补齐待发分支、忽略项、独有成果及外部依赖。

```powershell
$p = 'F:\Transfer'
.\cangeq.ps1 snapshot -OutputPath "$p\T0.json"
.\cangeq.ps1 handoff export -Before "$p\T0.json" -Scenario SystemVolume -OutputPath "$p\handoff.json"
.\cangeq.ps1 handoff report -InputPath "$p\handoff.json"
Get-FileHash "$p\handoff.json" -Algorithm SHA256
```

**③ 人工停止点。** 若考虑整个物理盘，改选 `WholeDisk` 并用新文件名重查。逐项核实 G0 独立副本与抽样读回、G1 数据及源码重建、G2 加密与启动恢复、G3 安装来源和授权、G4 离线驱动联网及账户恢复、G5 演练和回退。分别复核个人数据、源码和整机恢复，另存交接包摘要。盘符复用、路径不符、唯一成果未保全、校验异常或不明项均停止。保留已核验的工具副本和记录。真实 Windows 操作由本人另行决定。

**④ 新机。** 重新核验 ZIP，在解压目录先运行 `.\cangeq.ps1 inspect storage`。逐卷核对身份及交接包摘要，重新设置 `$p` 为实际交接目录。T0 选最后确认的旧机基线。

```powershell
$p = 'F:\Transfer'
.\cangeq.ps1 snapshot -OutputPath "$p\T1.json"
.\cangeq.ps1 handoff import -InputPath "$p\handoff.json" -After "$p\T1.json"
.\cangeq.ps1 handoff record -InputPath "$p\handoff.json" -After "$p\T1.json" -Checkpoint T1 -OutputPath "$p\step1.json"
```

**⑤ 分阶段复验。** 依次确认 T2 驱动与联网、T3 更新稳定、T4 目录、T5 软件、T6 配置与真实工作流、T7 本人重启后重跑。每次取新快照，用上一份 step 文件作输入并递增阶段与输出名。异常时 Ctrl+C 或关闭窗口，保留原件、错误和未完成文件，换新文件名复测。可选 Day7、Day30，不自动安排。
