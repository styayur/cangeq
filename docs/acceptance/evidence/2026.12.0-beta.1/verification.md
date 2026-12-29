# cangeq 2026.12.0-beta.1 验证记录

2026-12-29，Windows 本地开发候选，Windows PowerShell 5.1 与 PowerShell 7.7.0。以下记录限于迁移前的开发快照。正式发行请另核对 [GitHub Actions 运行记录](https://github.com/styayur/cangeq/actions/workflows/release.yml)及对应标签的来源证明。原始命令输出保留在私有工作目录。请在干净的 Windows 副本上对实际发布提交重跑原生 CI。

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

## Genesis 迁移复核

原仓库更名后仍为 GitHub 仓库 ID 1378504882。固定版本的 PFGAV 名单记录旧名称。发布时以原有名单和 GitHub 的仓库 ID 查询核对名称、所有者与公开状态，仅对同一身份映射新名称。使用相同提交的验证器检查签名、工作流、标签、提交、运行与尝试编号，以及公开附件的完整字节。

本次修订在 Windows PowerShell 5.1 和 PowerShell 7 分别通过 59 项 CalVer 断言和六组发布序列、15 项兼容检查、17 项契约检查、28 项预检断言、18 项执行回归与 15 项新机模拟。离屏加载实际 XAML 检查中英文标题和历史运行的只读限制。旧测试补齐了事件字段、启动日志依赖和环境模拟值。双引擎分别通过 16 项存储回归、66 项应用发现、24 项轻量执行、40 项启动器和 14 项 uv 防护检查。补充验证输出目录防覆盖、新仓库引导链接、取消与恢复的运行绑定，以及预检期间内容变化的处理。原生 CI 的结果以 [迁移 PR](https://github.com/styayur/cangeq/pull/53) 和主线准确提交为准。可丢弃运行器的单包安装不会改变 W1–W8 的状态。

## 未验收

[验收矩阵](../../windows-v2026.12.0-beta.1.json)的 W1–W8 均为 `NOT RUN`。没有运行真实安装、UAC 点击、干净机器部署、真实设置写入、重启/网络中断恢复、签名、物理换盘或完整重定向与分段下载测试。此快照未覆盖公开发布、远端更名、项目页切换及 GitHub 证明。继续跟踪 [#44](https://github.com/styayur/cangeq/issues/44)。
