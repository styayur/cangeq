# cangeq 2026.12.0-beta.1 验证记录

2026-12-29，Windows 本地开发候选，Windows PowerShell 5.1 与 PowerShell 7.7.0。以下是本轮逐项验证结果，未在 GitHub 托管运行器执行。原始命令输出保留在私有工作目录。请在干净的 Windows 副本上对实际发布提交重跑原生 CI。

## 双引擎回归

在仓库根目录按 `<engine> -NoProfile -STA -ExecutionPolicy Bypass -File ./tests/Run-<name>.ps1` 调用。两套引擎的以下套件最终均返回 0。

| 测试范围 | 套件名 | 结果 |
| --- | --- | --- |
| 兼容入口、旧配置、历史恢复、协议与安装行为 | Tests、WhinsetTests、ContractTests、CangeqTests、SetupTests、ReconcileTests | 旧命令与新入口共用实现。模拟执行覆盖普通安装、预览、未接受协议、审阅失效和审阅匹配。历史记录可查，取消与重试受限 |
| 权限、执行和包行为 | HardeningTests、BetaSecurityTests、BetaReliabilityTests、PackageRulesTests、ExecutionRegressionTests | 每引擎 27 项加固和 18 项执行回归。首次并行测试争用部署锁，5.1 有两项失败。隔离测试互斥量后并行重跑双引擎通过，生产锁保持原名 |
| 配置和工作空间 | GenesisPlanTests、GenesisStorageTests、GenesisSecurityTests、GenesisWorkflowTests、WorkspaceTests | 模拟卷身份及真实临时目录。工作空间 5.1 通过 33 项，7 通过 35 项 |
| 界面 | GuiTests | 各 35 项，无跳过。WPF 控件、审阅摘要、取消与恢复模型、CLI 数据契约 |
| 终端 | ShellTests，另加 `-RequireGitBash` | 每次 33 项通过。5.1、7、CMD、Git Bash 均对两个入口检查中文路径、引号、错误和离线计划。Nushell 不可用，明确未测 |
| 版本和恢复预检 | CalVerTests、SourcePreflightTests | 各 54 项版本断言和六组发行序列，26 项预检断言。含跨年、同月修订、旧版本、重复发行、共享工作树、压缩合并、未跟踪文件、外部资源、离线卷及同盘副本。权限拒绝使用合成异常 |

## 专项观察

- 直接读取 `v2.6.0` 和 `v3.1.0-beta.1` 标签中的 `config/genesis.json`。两套引擎均读出 SplitRoots 和 6 项默认选择，检查前后文件哈希一致。两份历史样本在 Git 中内容相同。不同结构另由 ReconcileTests 覆盖。
- 两个 STA 进程分别加载实际 XAML，应用界面的语言函数，切换选择及工作空间标签，离屏渲染 1120 × 740 并检查未授权按钮保持禁用。只加载视图与标签逻辑，未确认部署或实际目录创建。
- PSScriptAnalyzer 1.25.0 的 Error 级别为 0。两引擎解析通过，34 项软件目录依赖无环。
- 显式联网取回公开基准提交 `736a005f09d22e264c252980dee6fa2bf7b85cde` 的归档，在两套引擎上校验目标文件内容。案例不代表所有外部依赖均可恢复。
- 隔离副本中生成并复核测试用引导文件。两引擎生成的同一工作快照 ZIP 与校验清单一致。用模拟下载与 CLI 检查引导预览、接受协议、审阅摘要和元数据不匹配分支。未修改历史引导文件。

## 未验收

[验收矩阵](../../windows-v2026.12.0-beta.1.json)的 W1–W8 均为 `NOT RUN`。没有运行真实安装、UAC 点击、干净机器部署、真实设置写入、重启/网络中断恢复、签名、物理换盘或完整重定向与分段下载测试。实际发布、远端更名、项目页切换和 GitHub 证明均未执行。继续跟踪 [#44](https://github.com/styayur/whinset/issues/44)。
