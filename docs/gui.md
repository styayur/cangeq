# cangeq GUI

## Architecture Beta 3 · 工作站

在普通用户的 64 位 Windows 11 桌面运行 `cangeq-GUI.cmd`。入口使用系统 Windows PowerShell 5.1 和 WPF。若安全策略拦截，请停止并核验来源。保留 `-Classic` 原部署台及 `-Steward` 观察台。

1. **规划新电脑** 从模板开始。**采集** 只读取登记和元数据。**重装前刷新我的方案** 先选旧文件，复核变化并另存新文件。记录显示的 SHA-256。
2. **恢复我的工作站** 选择方案后可离线看目录、软件与人工项。刷新卷，重新核实当前固定 NTFS 工作卷和容量。切换日常、开发、按需组合。在软件页按名称、来源、类别或位置能力搜索，切换单项后从目录页复核。
3. 把 apps 改为 Software，再为 Notepad3 填入 `Editors\Notepad3`。请求位置随应用根变化。7-Zip 只有重新发现后才能显示原位复用。Chrome 由厂商决定。uv 的 Python 与缓存路径按相应根派生。位置和峰值未知时请留余量。先审阅并单独创建缺少的目录。
4. 软件审阅可联网。核对软件、来源、权限、环境变量和协议，严格位置模式会暂停不能保证位置的安装。移除未确定项再审阅。仅在新机确认后开始恢复。保留日志并看位置回读。重启或联网后重新审阅。用新普通终端检查编辑器、Git、语言环境和最小工程。

### 开发工具与新终端

旧方案导入后，初始化默认关闭。仅安装工具仍会设置审阅过的存储变量与 uv 保护入口。勾选初始化时，根据已选项检查全部配置任务，包括 Git LFS、Conda 等。确认后才下载和修改环境。导出保留开启或关闭的意图，不保留权限。

- fnm 的 Node 填主版本或完整版本，auto 优先复用可用默认版本，其次复用最新已装版本，缺少时下载 LTS。按项目 engines、.node-version 或 .nvmrc 核对。用户 PATH 前置已验证的实体目录，保留原 PowerShell 脚本和 Open-DevShell.cmd。切换项目版本时单独检查 fnm 会话。
- 用所选 Node 检查 npm。pnpm 留空即跳过。需要时按 packageManager 填精确的 12.x.y，npm 从官方 registry 获取对应 Windows 原生包，禁用安装脚本，验证版本后前置独立目录。其他版本请按项目说明手动配置。不要同时启用多个管理器。
- uv 根据 requires-python 和锁文件复用或安装一个 Python 3 分支或补丁版，前置 python-bin。当机器 PATH 有同名运行工具时，软件审阅会暂停初始化。冲突时先核对已有安装，手动选择管理方式。查看私有运行记录中的 RecoveryData，恢复修改前的用户变量和 PATH 前先保留后续更改。
- 重开普通 PowerShell 7，在可信的空目录用脚本绝对路径运行 `scripts\Test-DeveloperTerminal.ps1`。先核对路径，再加 `-CheckVersions`。可加 `-ProfilePath` 和 `-ExpectedDigest` 读取当前方案中的工具与版本约束，或按需指定 `-Tools git,gh,pwsh,fnm,node,npm,pnpm,uv,python,dotnet,codex`。对照 `pwsh -NoProfile`，检查登录脚本或代理注入。仅报告版本不代表工程可运行。另测 Git 暂存、venv 和可信小项目。若 dotnet 仅有运行时，按 global.json 从 Microsoft 安装对应 SDK 并复查 `dotnet --list-sdks`。

![合成数据的目录与软件预览](assets/architecture.png)

## Stewardship 重装准备

解压 Stewardship Beta 后，用普通账户在解压目录执行 `.\cangeq-GUI.cmd -Steward`，可直接打开交接工具。此入口避开常规部署界面的启动扫描、会话日志和安装器初始化。若已打开部署界面，点顶栏 **重装准备** 进入相同窗口。两种入口共用单实例锁。部署界面原有的环境检测会继续运行。

在“工作空间”下拉框选择一类检查，再选操作。按 **i** 展开随包的离线指南，再按一次回到证据。表格支持列排序。输入关键词筛选名称、状态和建议。按 Tab 移动焦点，回车或双击结果行展开证据，选中文本后按 Ctrl+C 复制完整路径。切换语言保留输入与结果，技术标识和原始证据保留原文。

| 工作空间 | 实际操作 |
| --- | --- |
| 环境观察 | 选择“环境快照”，给出新建报告 JSON 的完整路径，保存 T0。勾选“仅输出脱敏摘要”时不能用作基线。 |
| 空间分析 | 指定健康目录或一份范围清单，按需限制深度、条目和秒数。取消扫描会保留已观察范围和未覆盖项。用两次同口径报告比较变化，或输入[独立预算](inspect-storage.md)。 |
| 项目源码 | 先按目录发现项目。正式复核使用指定目标与必要输入的项目清单，查看待发增量。核验公开目标仅在勾选联网时向 GitHub 请求证据。 |
| 任务复核 | 输入[任务说明与状态路径](projects-tasks.md)。登记或确认下一步会先要求确认。执行退役预览，检查独有交付物和其他引用者。仅在明确公开授权时允许联网。 |
| 配置漂移 | 比较两个私有快照，或对照期望配置。对照时不填写快照路径会现场观察。结果仅作建议。 |
| 重装交接 | 使用旧机基线，选择仅系统卷或整个系统物理盘。评估影响后导出私有交接包。导入时核对身份和未决项。每个检查点使用独立观察与新输出路径，按[操作单](day-of.md)继续。 |

报告路径可留空，仅导出交接包和记录阶段时必填。使用已有目录、完整路径和新的 `.json` 文件名，避开检查范围。任务状态另行管理。提交写入后请等待完成。若显示 Partial、Unknown 或错误，先核对权限、卷和路径，再缩小范围重试。请保留原始文件，退出时关闭窗口。工具不删除文件，不能证明已备份或允许擦除。

## 经典部署界面与目录蓝图

**设置 → 工作空间** 仍用于目录初始化。[目录蓝图与快照 / Workspace guide](workspace.md)。软件选择与目录预览各自确认。

Windows 11 上将完整 ZIP 解压到独立文件夹。在该目录打开普通 PowerShell。Architecture Beta 3 请运行 `.\cangeq-GUI.cmd -Classic`。Genesis 和 Stewardship 可双击 `cangeq-GUI.cmd`。旧入口 `Whinset-GUI.cmd` 仍可用。默认跟随 Windows 界面语言，右上角可切换本次会话语言。按 Tab 移动焦点、空格勾选、Ctrl+Tab 切换标签。点 i 查看说明。

1. **选择**。默认六项保持不变。基础、开发、AI、工程预设按目录 Profile 的组叠加。自定义从空白开始，我的环境恢复最后一次“保存为我的环境”保存的选择。搜索和筛选不会清空勾选或重新检测。技术详情显示来源、标识与分组。
2. **审阅**。进入即后台生成计划，核对安装位置、复用、权限、阻断与警告。选择或生效设置变化后必须重新审阅。存储草稿先保存或放弃。
3. **部署**。继续后点击确认部署并确认协议。执行进程重新探测，决策变化时拒绝运行。机器级操作沿用同账户 UAC。取消只停止后续调度。
4. **结果**。查看验证、复用、失败与待处理统计。查看失败原因，打开运行目录。复制脱敏摘要只包含计数、退出码与重启标记。导出完整 JSON 和原始日志仍需人工审查后分享。

设置包含只读环境检查、恢复、存储和完整配置。启动后如有待恢复项会显示入口。重启后先复查，确认后仅重试刚刚审阅的运行编号，同版本可信计划才可继续。存储只在保存时写入，保留 .bak，绝不自动迁移数据或改用系统盘。详见[配置](configuration.md)和[恢复](recovery.md)。

软件预设只包含 `{"SchemaVersion":1,"Packages":["Git","uv"]}`。导入替换勾选，不执行。个人预设使用启动时 GUI 设置路径旁的 `my-environment.json`，完整机器配置仍通过设置导入导出。beta.2 旧式预设含 Storage，是完整配置，导入前请核对磁盘。

## English

In Architecture Beta 3, double-click `cangeq-GUI.cmd` to open the workstation wizard. From a standard PowerShell in the extracted folder, use `.\cangeq-GUI.cmd -Capture` to save the old PC’s selections and keep their digest separately. On the new PC use `.\cangeq-GUI.cmd -Restore`, verify the profile and volume, then review folder creation separately from software and runtime changes. Back up files independently. [Reinstallation checklist](day-of.md)

For Stewardship, run `.\cangeq-GUI.cmd -Steward` from the extracted folder to bypass deployment startup checks. Alternatively, choose **Stewardship** from the classic deployment window. Press **i** for local input formats. Choose Observation for a private baseline, Capacity for a bounded scan, Projects and Tasks for changes and retirements, Changes for drift, and Reinstallation for an impact assessment, export or checkpoint. Select a row and press Enter to inspect evidence. Ctrl+C copies selected text. Review incomplete results before retrying.

Explicit task registration and advancement update the chosen ledger after confirmation. Allow online access only for approved public projects. Use a new absolute JSON path outside the scanned roots for reports. Export and record require a new file. An independent backup remains essential. [Handoff guide](stewardship.md) · [Day-of checklist](day-of.md)

### Classic deployment

In Architecture Beta 3, run `.\cangeq-GUI.cmd -Classic`. In Genesis or Stewardship, start `cangeq-GUI.cmd` as a standard user. Add profiles or select Custom to clear. Save as mine stores a separate selection. Import only changes checkboxes. Review automatically probes again. Check locations and warnings, continue and confirm deployment. Results distinguish verification from installer exit. Copy diagnostics includes counts, exit code and restart flag only. Settings contains environment checks, recovery, storage and full configuration. After an upgrade generate a new plan. [CLI](cli.md) · [Contracts](interface-contract.md) · [History](../CHANGELOG.md)
