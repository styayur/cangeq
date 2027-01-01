# 项目与任务复核 / Projects and tasks

适用于 Stewardship Beta 2 和 Architecture Beta 3 的独立 ZIP。普通账户进入解压目录，或运行 `.\cangeq-GUI.cmd -Steward`，选择“项目源码”或“任务复核”。只检查已授权的健康目录，先暂停编辑和 Git 操作。示例均为合成路径，请自行替换。复核输出包含路径和提交标识，仅私下保存。不要把个人资料、课堂作业或独有实验数据登记为可丢弃任务。

## 不带走旧工作区时，下一版会缺什么

```powershell
$p = 'D:\Review'
.\cangeq.ps1 projects discover -Root 'D:\Work'
.\cangeq.ps1 projects inspect -Root 'D:\Work' -Json
.\cangeq.ps1 projects recovery-plan -InputPath "$p\targets.json" -OutputPath "$p\projects.json"
.\cangeq.ps1 projects recovery-plan -InputPath "$p\targets.json" -Filter Pending -Json
```

`discover` 只找 Git 工作目录及其关系。`inspect` 与 `recovery-plan` 都重新核对本地增量。应安装近期可信的 Git for Windows 并放在项目之外。缺少 Git 时保留 `GitUnavailable`，可稍后补测。根目录发现默认对比 `refs/remotes/origin/main`。准确指定发布基线可改用 `targets.json`。

```json
{
  "SchemaVersion": 1,
  "Projects": [
    {
      "Path": "D:\\Work\\project",
      "Repository": "sample/project",
      "TargetVersion": "refs/remotes/origin/main",
      "Public": false,
      "PublicRef": "heads/main",
      "RequiredFile": ["package-lock.json"],
      "Completed": false
    }
  ]
}
```

- 每行是一个仓库。显式 `Repository` 用于归组，否则只按已核对的共用 Git 目录归组。多分支、多工作树各列一项。链接工作树要求主副本也在检查范围，并验证双方标记。共享历史保留复核项。`Targets` 记录各自证据，`Histories` 对本地对象库去重。
- 逐项目看 `Status` 和 `Details`。`PendingDelta` 先保留，再对照下一版所需的分支、源码及锁文件。`Evidence.Changes` 用 Git 短格式的两列表示暂存和未暂存，`??` 是未跟踪，`!!` 是忽略。`Branches` 列出本地分支与目标树的关系。压缩合并后内容相同可见 `TreeEquivalent`。`Undetermined` 要补测，包括未知引用、stash、浅克隆、缺索引、忽略文件、子模块、LFS、缺少输入或权限。
- 对已结束的目标显式设置 `Completed: true`。清洁且有覆盖基线时列为 `Completed`，默认排除历史副本。`-Filter Excluded` 只看此类，`-Filter Pending` 只看待发增量。总数与范围缺口始终保留。离线跟踪引用可能过期，`HEAD` 无法证明远端可恢复。保存用于交接的项目报告时请省略筛选。
- `RequiredFile` 是项目内相对文件名。项目外材料另列为任务未决项。可选 `RecoveryCopy` 填独立 Git 副本的绝对路径，同盘无法抵御整盘失效。`HistoryIntegrity` 只检查目标本地对象连通性。可以附加 `Rebuild` 对象，字段为 `Commit`、`Result`（`Passed` 或 `Failed`）、`CheckedUtc` 和 `Evidence`，只记录本人针对同一提交的重建结果。未实际重建时省略。

### 公开 GitHub 目标

仅在已获准向 GitHub 发送公开仓库名和目标提交 ID 时将相关记录的 `Public` 设为 `true`，复查清单后执行。

```powershell
.\cangeq.ps1 projects verify -InputPath "$p\targets.json" -Online -Json
```

可选 `PublicRef` 会把指定公开引用名发到 api.github.com，核对分支或轻量标签是否仍指向目标。缺省时引用状态为 `NotChecked`。向 codeload.github.com 取回归档，按路径和 Git blob 逐项匹配。`RemoteRecoverable` 只覆盖该提交的归档内容。另查历史、外部依赖、LFS 实体以及真实构建。无自动 fetch、凭据、仓库钩子、未知远端或自动重试。一次项目核验命令串行发出最多 4 次引用请求和 4 次归档请求，每个归档 64 MiB 压缩、128 MiB 展开。遇限流、超时或不一致时缩小清单并保留缺口，避免频繁重试。Architecture Beta 3可在一个清单中分批核对最多 1024 个目标，整体共享请求和时间预算。查看 `Batches` 中的范围、时间和待复查路径。通过 `-Before` 指向上次完整报告，优先复查超出预算、未知和超过七天的目标。上次结果只改变顺序。所有目标重新检查，联网仍需本次逐项同意。同一轮内相同仓库、引用、提交及目标树可共享成功的归档比较，保留全部目标分母。Stewardship Beta 2 的清单最多 64 个目标，每棵树限 50,000 条目，每个仓库最多比较 32 条本地分支，超时 300 秒后不再启动新项目。旧版[单项目检查](source-preflight.md)仍可使用。

## 任务如何结束

准备私有 `task.json`。每项只对应一个任务，可列多个项目和共享目录。`Source` 可用 `Git`、`Codex`、`Qoder` 或 `Manual`。目录线索 `InferredSource` 仅供参考。请本人确认归属，核实全部交付物并更新未决项，工具不读取客户端会话数据库。

```json
{
  "SchemaVersion": 1,
  "Id": "next",
  "Source": "Codex",
  "OwnershipConfirmed": true,
  "WorkDirectory": "D:\\Work\\project",
  "Projects": [
    {"Path": "D:\\Work\\project", "TargetVersion": "refs/remotes/origin/main",
     "Repository": "sample/project", "Public": false, "PublicRef": "heads/main"}
  ],
  "Shared": ["D:\\Work\\shared-inputs"],
  "Deliverables": [
    {"Path": "D:\\Artifacts\\example.pdf", "DeliveredTo": "D:\\Deliveries\\example.pdf"}
  ],
  "Activity": ["release candidate"],
  "Retention": "Review",
  "Open": ["核实外部构建输入"]
}
```

```powershell
$s = "$p\tasks.json"
.\cangeq.ps1 tasks register -InputPath "$p\task.json" -StatePath $s
.\cangeq.ps1 tasks preview -StatePath $s -Id next -Json
.\cangeq.ps1 tasks list -StatePath $s -Filter Pending
.\cangeq.ps1 tasks advance -StatePath $s -Id next
.\cangeq.ps1 tasks advance -StatePath $s -Id next -Online
.\cangeq.ps1 tasks list -StatePath $s -Filter Excluded
```

1. `register` 在独立目录建立版本 1 的 `cangeq.tasks` 记录。相同输入重复登记不写入。改动已有任务时，在任务说明顶层增加 `ExpectedRevision`，数值取 `list` 的当前 `Revision`，重新登记会回到 `Active`。冲突时保留原件，核对最新记录后再操作。`list`、`preview` 只读，显示项目、交付物、逻辑字节、共享引用和未满足条件。
2. `advance` 每次最多确认一步。示例仍有 `Open`，会留在 `Active`。解决后填 `[]`。`Retention` 取 `Active`、`Confirm` 或 `Forever` 会保留任务。进入 `Delivered` 需本人确认、无待发线索和未决项、交付物在任务范围外有匹配副本。逐项校验 SHA-256，输入与副本合计上限 128 MiB，不接受硬链接。若本人明确排除某项，用该项 `ExcludedReason` 写明原因。无独有交付物时填 `Deliverables: []`，另以 `NoUniqueOutputs` 记录理由。
3. 只有已获允许的公开仓库才可用 `-Online` 确认 `Verified`。再次离线确认 `Retired`，最后再用 `-Online` 复核 `Reclaimable`。`BlockedBy` 中的占用者须先分别复核并退役。未解决的所有权、引用、依赖、仅有一份的交付物或新改动均阻止建议。七天后或证据改变时结论失效，请重查并更新登记。`RecordedStage` 保留上次记录，`Status` 为当前复核结论。`VerifiedAt` 使用 UTC Unix 秒。
4. 工作目录只记录路径、大小、修改时间形成的变化线索，逻辑长度不代表可回收量。要看实际分配与硬链接，请用[容量分析](inspect-storage.md)。观察、排除迁移和回收建议都不授予删除许可。仅 `register` 和 `advance` 可按上述条件原子更新独立状态，报告另存新文件。不要将未受信任的清单当成授权，也不要在记录中放入秘密。

## English quick start

Use the commands and synthetic JSON above in the extracted ZIP. Choose a healthy local root or a private manifest of explicit project targets. Keep reports and state outside all worktrees. Install recent Git for Windows separately if needed. Discovery and inspection start offline. Review each `PendingDelta` and `Undetermined` target, including other branches, ignored files and external inputs. `Completed` is a task classification. An offline tracking ref can be stale. Only authorize `Public: true` and `-Online` for approved public GitHub projects. The repository, commit and optional public ref are disclosed to GitHub. Beta 2 accepts up to 64 targets and Beta 3 up to 1,024. Each invocation shares a limit of four ref requests and four archive requests across its batches. Archive verification cannot establish a reproducible build or independent backup.

Register a private task with all its projects and output copies. Preview dependencies and preserve unique work. Re-register edits with the current `ExpectedRevision`. Confirm one step at a time through Delivered, Verified, Retired and Reclaimable. Verification and the final review require explicit online permission. Observations never advance state. Evidence expires after seven days. A suggestion never authorizes removal. Exit 0 reports successful observation only. [Offline handbook](stewardship.md)
