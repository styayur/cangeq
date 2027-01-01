# Stewardship · 检查与交接 / Inspection and handoff

以下以 cangeq v2026.12.0-beta.2 独立 Windows ZIP 为例。使用 Architecture Beta 3 时，先核对[卷检查范围的变化](inspect-storage.md)。日常安装推荐 Whinset v2.6.0。Genesis 仅支持[单项目预检](source-preflight.md)。另见[重装当天操作单](day-of.md)、[配置兼容](cangeq.md)、[GUI](gui.md)和[发行变更](../CHANGELOG.md)。

## 操作顺序

在普通 Windows PowerShell 5.1 或 PowerShell 7 中打开解压目录。可改用 `.\cangeq-GUI.cmd -Steward`，从下拉菜单选择观察、容量、项目、任务、差异或重装交接。运行 `.\cangeq.ps1 help handoff` 查看参数。默认离线，观察命令不建立安装会话、请求提权或刷新软件源。`-Json` 输出完整对象，`-OutputPath` 仅在已有本地目录创建新的绝对路径 .json。保留旧文件，使用长路径名，避开链接、网络、云端占位、未经批准的卷与被查目录。退出 0 仅表示报告生成，参数和写入失败退出 2。

1. 用 [inspect、capacity](inspect-storage.md) 查看来源覆盖、同盘分区和目标峰值。缺失、拒绝、离线或部分覆盖要逐项确认。`-Share` 仅输出脱敏来源汇总，不能作基线。
2. 用 [projects、tasks](projects-tasks.md) 对照 GitHub 和下一版目标。只检查明确选定的目录。仅对已授权公开项目显式使用 `-Online`。已结束任务默认不迁移，仍需保留独有源码、研究成果和个人资料。仅 `tasks register` 和 `tasks advance` 更新指定状态。回收止于建议。
3. 用全量 `snapshot` 保存 T0，导出私有交接清单。手工指定可信目录，不要把记录放入项目树。任何人都能重新计算摘要，须另存可信文件哈希。导入不会打开记录中的路径或还原软件。独立验证加密、个人资料、外部输入和真实构建。
4. 在下一阶段重新采样。比较后仅供审阅。部署需另行检测、生成并审阅新计划，旧报告和哈希不能重放。普通 `apply` 会接受协议并开始安装。

## 配置差异

```powershell
$p = 'F:\Transfer'
.\cangeq.ps1 diff -Before "$p\T0.json" -After "$p\T1.json" -Json
.\cangeq.ps1 reconcile plan -InputPath "$p\policy.json" -After "$p\T1.json"
```

省略 `-After` 时，`reconcile plan` 现场采集。`diff` 可附同一 `-InputPath` 读取例外和时效。策略从 Public → Scenario → Private → Device 逐层覆盖同一 Kind、Scope、Key，在 Overrides 保留决策来源。只列已批准的目标，设备路径只放私有文件。按实际快照的 Source 与 Scope 填写，例如下列合成片段。版本策略可选 Exact、Minimum、AutoUpdate。例外匹配来源与具体值，需理由和截止 UTC。默认有效窗口 30 天，过期、权限或范围不一致时查看 Reasons。PATH 用序号表示顺序，进程解析受注入影响，普通终端需单独确认。

```json
{"Schema":"cangeq.policy/1","MaxAgeDays":30,
 "Public":[{"Kind":"Software","Scope":"Machine","Source":"Fixture","Key":"Editor","Value":"2.0","VersionPolicy":"Minimum"}],
 "Scenario":[],"Private":[],"Device":[],
 "Exceptions":[{"Kind":"Software","Scope":"Machine","Source":"Fixture","Key":"Editor","Value":"1.9","Reason":"Offline lesson","UntilUtc":"2027-01-05T00:00:00Z"}]}
```

## 重装前与重装后

在[操作单](day-of.md)基础上，`handoff impact` 只看影响，`handoff export` 保存带 SHA-256 的 cangeq.handoff/1。场景为仅系统卷 SystemVolume 或整个物理盘 WholeDisk。无盘符分区、未知映射、被排除位置、WSL 自定义虚拟磁盘和链接目标须人工核实。可用 `-ProjectsPath` 带入完整项目报告摘要，`-InputPath` 带入私有需求。清单仅记录快照、阶段和声明，不收集源码、文档内容、浏览器会话或密钥。不要把口令、密钥或敏感正文写进任何字段。

```json
{"Schema":"cangeq.needs/1","Workflows":["Open editor and rebuild"],"UniqueData":["Synthetic lab notes"],"Pending":["Network driver"],
 "Recovery":{"Source":{"Status":"Failed","Reason":"Missing build input"}},
 "Gates":[{"Id":"G0","Status":"NotRun"},{"Id":"G4","Status":"Confirm"}]}
```

Architecture Beta 3导出时若未指定参数，会在基线旁检查 `needs.json` 和未筛选的 `projects.json`。缺少证据会列入阻断原因。可在需求的 `Exclusions` 中为范围外项目记录 Name 与 Reason。已知待发增量仍保留。T0 后按 T1 到 T7、Day7、Day30 顺序使用新文件追加。查看时间线和原始来源。手工勾选无法证明独立介质可恢复。

G0–G5 含义见操作单。Verified、Failed、NA 必须有 Reason，NotRun 和 Confirm 分别表示未测和需本人确认。Recovery 下 Source、PersonalData、Machine 的 Verified 或 Failed 均是本人提供的声明。未知保留 Unknown。导入校验失败请保留原件。即使绑定一致也不会自动迁移或授权清盘。盘符和身份冲突时禁止按原路径推断对象。

```powershell
.\cangeq.ps1 handoff impact -Before "$p\T0.json" -Scenario WholeDisk -InputPath "$p\needs.json"
.\cangeq.ps1 handoff export -Before "$p\T0.json" -Scenario SystemVolume -InputPath "$p\needs.json" -ProjectsPath "$p\projects.json" -OutputPath "$p\full.json"
.\cangeq.ps1 handoff record -InputPath "$p\step1.json" -Checkpoint T2 -After "$p\T2.json" -ReviewPath "$p\needs.json" -OutputPath "$p\step2.json"
.\cangeq.ps1 handoff report -InputPath "$p\step2.json" -OutputPath "$p\review.json"
```

每次 record 都从已有交接包生成新包。通过 `-ReviewPath` 提供新版需求及证据。后续可从任一独立文件继续，不得重复写同一阶段。report 对照 T0 和最后追加或指定的快照。第 7 天复核启动项、更新与 PATH，第 30 天复核容量、项目可构建性和独立副本。记录方式同 T2，Checkpoint 改为 Day7 或 Day30，输出文件名同步更新。没有计时器或后台任务。JSON 文件上限 32 MiB。

## English offline guide

If you use Architecture Beta 3, first review [which drives are inspected](inspect-storage.md). The following example uses the unsigned Stewardship Beta 2 ZIP on Windows 11 with standard Windows PowerShell 5.1 or PowerShell 7. Compare the download with SHA256SUMS.txt using the first block in [day-of.md](day-of.md). Work in a new extracted folder. Stop on mismatched hashes, execution restrictions, missing evidence or inaccessible volumes. Keep the original files. Ctrl+C or close the window to exit. Ordinary apply starts installation.

Start with `.\cangeq.ps1 inspect storage`. Use `inspect all` for a private snapshot or `-Share` for source counts. `capacity scan -Root` scopes metadata collection. [Capacity](inspect-storage.md) and [project and task guides](projects-tasks.md) explain the file formats. Git for Windows is optional for inventory. Recheck sources later if unavailable. Verify only approved public projects online. Retain unique changes and external inputs. No automatic cleanup. Commands are offline by default and skip session logging, installer setup and elevation. Use full local paths outside observed folders. Task registration and advancement write explicit state. Other reports require new output files.

Use the commands in the day sheet to export T0 and compare T1. SystemVolume assumes the data volume is retained. WholeDisk includes other partitions on the system device. Confirm identities and read back independent copies before deciding on any real operation. Review G0 backup readback, G1 project and data recovery, G2 encryption and boot recovery, G3 sources and access, G4 drivers, network and account access, G5 rehearsal and fallback. A handoff is a private integrity-checked inventory, never a backup or erase approval.

Record fresh snapshots at T2 connectivity, T3 updates, T4 directories, T5 software, T6 workflows and T7 after your own restart and retest. Supply the previous bundle and a new output path each time. Optional Day7 and Day30 checks use the same syntax. The examples above show policy precedence, expiring exceptions and manual gate decisions. Compare any two snapshots with diff or compare approved settings with reconcile plan. Neither authorizes execution.
