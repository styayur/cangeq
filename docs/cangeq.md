# 从 Whinset 升级到 cangeq

[变更记录](../CHANGELOG.md) · [接口契约](interface-contract.md) · [恢复边界](recovery.md) · [验证记录](../VALIDATION.md)

## 在新目录试用

旧安装与部署记录留在原位。先从独立目录运行 `.\cangeq.ps1 version -Json`，检查 `RepositoryRoot` 和 `Version`，防止 PATH 仍指向旧版。再用 `.\cangeq.ps1 plan -Offline -Json` 审阅选择与目录。离线预览看不到完整的实时安装状态，执行前需在线重新生成计划。

重装前需要核对 Git 源码时，可单独运行[源码恢复预检](source-preflight.md)。指定一个工作树和目标引用，确认本地增量、外部依赖及独立恢复证据。报告可能包含私人路径，不要直接贴到公开 issue。只读检查与安装流程相互独立。

## 兼容矩阵

| 范围 | 旧标识 | 当前行为 |
| --- | --- | --- |
| 终端 | `whinset.ps1`、`.cmd`、`.sh`、`.nu` | 优先 `cangeq` 同名扩展入口。共享参数、退出码与 UTF-8 JSON，兼容入口不打印迁移提示 |
| 桌面 | `Whinset-GUI.cmd`、`Start-Whinset.cmd`、`Prepare-Whinset.cmd` | `cangeq-GUI.cmd`、`Start-cangeq.cmd`、`Prepare-cangeq.cmd` 与原入口共用实现。`Run.bat` 保留 |
| 模块与自动化 | `src/Whinset.psd1`、`Invoke-Whinset`、`whinset` | 保留 GUID、函数与旧别名，新增 `cangeq` 别名。`version -Json` 保留 `Name=Whinset`，用 `ProductName=cangeq` 标识新品牌 |
| 进程设置 | `WHINSET_*` | 以下七个用户覆盖项也可用 `CANGEQ_*`。两者非空且不同会列出变量名并中止，不回显值 |
| 持久化 | `settings.json`、`storage.json`、`development.json`、既有 `whinset` 路径 | 沿用原位置和读取顺序，不为改名搬迁。配置写入保持旧键，旧程序可识别。不要在两套程序间交替保存不同配置 |
| 安全与恢复 | `Local\Whinset-v2`、`Whinset.Gui.SingleInstance` | 沿用部署和 GUI 互斥量。运行状态、取消标记和日志位置不按品牌分叉。请先用原版结束活动任务 |
| 数据格式 | `WhinsetVersion`、`WhinsetGenesisHandoff`、计划 3、事件 1 | 序列化键和协议版本不随日历变化。历史状态可查询，§Recovery.ReadOnly§ 为真时不提供重试命令。缺失计划、运行标识不符或跨版时拒绝写入取消标记，跨版重试或沿用旧授权会被拒绝，必须重新生成并审阅 |
| 发布 | 历史 `Whinset-v*.zip`、旧标签和引导文件 | 保留原校验值与历史链接。Beta 改用 `cangeq-vYYYY.M.MICRO-beta.N-windows.zip`，RC 和正式版不带 `-windows`，按发行清单选择准确文件名 |

可用的覆盖项为 `DATA_ROOT`、`STATE_ROOT`、`LEGACY_STATE_ROOT`、`STORAGE_CONFIG`、`INSTALL_ROOT`、`SKIP_PATH_UPDATE` 和 `SESSION_LOG_ROOT`。例如，旧的 `WHINSET_STORAGE_CONFIG` 和新的 `CANGEQ_STORAGE_CONFIG` 必须指向相同字符串或只设置一个。`WHINSET_MUTEX_NAME` 等内部测试开关保持原名。更改布局前先执行 `storage inspect -Json`，确认生效来源与文件。保留旧版恢复所需的设置副本。

普通 `apply` 会开始安装并接受协议。`-AcceptAgreements` 可显式传入，省略也不会变成预览。仅查看请运行 `plan` 或 `apply -PlanOnly`。传入 `-ExpectedReviewHash` 时必须显式接受协议，仅支持核心软件，执行时重新检测，决策变化即拒绝。GUI 确认部署时传入两者。目录创建使用独立的 `workspace apply -ConfirmCreate -ExpectedReviewHash`。

## 版本和发布

唯一产品版本定义在 `src/Whinset/00-Constants.ps1`。`ModuleVersion` 仅保留数字核心。构建检查模块、产品目录、发行说明、验收矩阵和归档身份，`cangeq-release.json` 记录完整版本。旧 2.x 和 3.x 只按历史版本识别。

按 UTC 实际发行年月编号。月份无前导零，当月首个正式版从 0 开始，同月修订依次加一。目标版本可先发 `-beta.1`、`-beta.2`、`-rc.1`，正式版高于同核心预发布。按数字段比较，如 `v2026.12.0`、`v2026.12.1`、`v2027.1.0`。跨月未发候选重新编号、构建和验证。预发布不接管 Latest。已发布标签、附件、签名、历史证据和已固定的 `beatwin.txt` 不重写。

## 远端切换清单

1. 待维护者单独授权后，复核 GitHub 原仓库 ID `1378504882`、默认分支、最新提交、规则、开放 PR 和目标名。若目标存在，先比对 ID，禁止覆盖。仅在原仓库上更名。
2. 更新受控克隆的 origin、Pages、项目和模块链接、引导模板、工作流引用与权限。已签发的历史文件保持原样。用 `git grep styayur/whinset` 逐项区分当前链接与历史标识。
3. 从新地址核对原提交、标签、旧仓库跳转与附件 SHA-256。分别验证 Pages 新路径、两种语言、静态资源、外部 Actions 调用和只读验证工作流。不要复用旧名。
4. 对待合并的准确提交运行仓库原生 CI 并核对 GitHub Rulesets。独立完成实机验收、签名与发布审批。未切换时继续使用原仓库地址，回退可直接从保留的旧目录启动原版。
