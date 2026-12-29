# 源码恢复预检 / Source recovery preflight

Genesis Beta 的 `source-preflight` 只观察指定的一个 Git 工作目录。需要 Windows、PowerShell 5.1 或 7 和支持 `--no-lazy-fetch`、`check-attr --source` 的 Git for Windows。检查前暂停编辑，等同步和 Git 操作结束。对已出现读错的磁盘，先安排安全读取，避免在原盘上扫描。

## 离线检查

下面是虚构路径和仓库。使用本地绝对路径和工作目录根。不要指定整卷、网络位置或多个项目的父目录。

```powershell
.\cangeq.ps1 source-preflight -Project 'C:\work\sample' -TargetVersion refs/remotes/origin/main -Json
.\cangeq.ps1 source-preflight -Project 'C:\work\sample' -TargetVersion v1.2.0 -RequiredFile 'src/app.ps1','package-lock.json' -RecoveryCopy 'D:\copies\sample' -OutputPath 'C:\reports\sample.json'
```

`-TargetVersion` 是本地可解析的提交、分支、标签或 `HEAD`。建议使用完整引用或完整提交 ID，并记录返回的 `TargetCommit`。要查待发增量，请选择最后已知的发布或整合基线。选择 `HEAD` 会让目标与当前提交相同，无法由二者差异判断有没有未推送的提交。远端跟踪分支也可能过期。

`-RequiredFile` 列出项目内必需的相对文件路径。路径须同时存在于工作目录和目标树，大小写与 Git 一致。把平台资源、生成前的输入和锁文件也纳入检查。未列出的外部依赖、构建工具、密钥恢复、其他分支、暂存栈和其他工作树需要另行核实。

`-RecoveryCopy` 只检查指定副本的 Git 数据是否独立于工作树链接、是否有该提交对象，并尽可能核对物理磁盘编号。`SameDisk` 不能抵御同盘损坏。`DifferentDisk` 和 `ContainsCommit` 也无法证明完整恢复、文件内容齐全或可构建。副本结果单列于 `Evidence.Copy`，不会提升恢复结论。

## 显式联网

```powershell
.\cangeq.ps1 source-preflight -Project 'C:\work\sample' -TargetVersion v1.2.0 -Online -Repository example/sample -Json
```

只对已获准的公开项目使用。该命令向 `codeload.github.com` 发送指定仓库标识和本地解析出的目标提交 ID。不会采用仓库配置的地址、发送凭据、更新引用或切换分支。只在内存中取回该提交的 ZIP，核对每个路径和 Git blob ID。对于显式标为 `text eol=crlf` 的小文件，允许先还原行尾再复核。归档上限为压缩后 64 MiB、展开后 128 MiB。拒绝 HTTP 重定向。归档不一致、访问失败或缺少实体会留下未决项。

检查范围限于该提交的文件字节，不能证明远端分支仍指向它、它可长期访问、Git 历史完整、可执行位已还原，或项目能构建。擦除旧盘之前还需在独立介质上实际恢复并验证下一版。联网或申请 `Completed` 时，如果发现目标引用、工作树或索引变化，预检不会将结果提升为已验证或已完成。请等编辑和同步结束后重新检查。

## 读懂结果

输出始终是单个 JSON 文档。`ExitCode=0` 表示生成了观察结果，恢复结论须查看 `Status`、`Issues` 和 `Evidence`。请求参数或报告路径无效时退出 2。不要把任何状态当作删除许可。

| Status | 判定范围 |
| --- | --- |
| `RemoteRecoverable` 远端可恢复 | 联网取回的目标文件逐项匹配，当前检查未发现本地增量和未决项。 |
| `PendingDelta` 待发增量候选 | 暂存、未暂存、未跟踪文件或领先于指定基线的独有文件树。还须判断是否属于下一版、是否已在其他分支或 PR 保存。即使指定了 `-Completed` 也保留这些线索。 |
| `Completed` 已结束 | 显式传入 `-Completed`，工作目录无待审查改动，已被基线覆盖或文件树相同，且基线是本地缓存的完整 `refs/remotes/…` 引用或已验证的远端归档。仅表示任务归类，离线时远端恢复仍未经验证。 |
| `Undetermined` 待判定 | 证据不足，包括仅离线看到提交、树分叉且不同、忽略项待复核、LFS 指针、子模块、共享历史、离线卷、无权限或 Git 读取失败。 |

例如，仅有一个未跟踪源码文件时，即使声明任务已完成，精简后的结果如下。

```json
{
  "Status": "PendingDelta",
  "CompletedRequested": true,
  "Evidence": {
    "Staged": 0,
    "Unstaged": 0,
    "Untracked": 1,
    "Remote": "Offline"
  }
}
```

## 读取和写入边界

命令不初始化安装器、软件源、提权流程或普通会话日志。Git 子进程禁止延迟取回、可选索引写入、系统与用户 Git 配置及钩子。预检会枚举指定目录和 Git 元数据，每个目录树至多 50,000 项。链接工作树的外部 Git 目录、重解析点、嵌套仓库、浅克隆、共享对象库、配置包含和自定义过滤器等不会被自动跟随或修复。请单独处理这些目录。对 LFS 指针和子模块保留未决项，需另行取回实体并验证。

默认只输出到标准输出。`-OutputPath` 只能在已有本地目录中创建新的 `.json` 文件，放在检查范围之外。请使用完整的长目录名，避免 8.3 短路径别名。报告包含本地路径和提交标识，应私下保存。不会创建目录、替换报告、安装、自动推送、删除或修改设置。

## English

Run this from the extracted Genesis folder on Windows with PowerShell 5.1 or 7 and a recent Git for Windows. Replace the path and ref. Use a healthy local working tree and pause edits during the check.

```powershell
.\cangeq.ps1 source-preflight -Project 'D:\work\example' -TargetVersion refs/remotes/origin/main -Json
```

The command inspects a single project offline by default. `HEAD` alone cannot tell you whether changes were pushed. A cached remote ref can be stale. For public repositories only, `-Online -Repository owner/name` sends that repository name and the resolved commit ID to GitHub to compare the archive. No credentials are sent. `-OutputPath` requests a new JSON file in an existing local directory outside the project. Use long directory names. Repeat the check if the ref, worktree or index changes during inspection. Keep paths and reports private.

Exit 0 means a report was generated. Read `Issues` and `Evidence`. `PendingDelta` flags local changes to review. `Undetermined` means evidence is missing. `Completed` requires an explicit declaration and baseline checks. `RemoteRecoverable` concerns the checked archive only. Verify other refs, LFS objects, submodules and external dependencies separately. Rebuild independently before deleting anything.

[CLI](cli.md) · [安全模型](security-model.md) · [变更记录](../CHANGELOG.md)
