# cangeq

**Windows 工作站全生命周期管理工具** · 原名 Whinset

重装 Windows 11 前，核对哪些源码还需要备份。新机就绪后，审阅软件与开发工具清单，复用已验证的安装，并在选定的磁盘上补齐工作目录。

[官网](https://styayur.github.io/cangeq/) · [English](README.md) · [迁移指南](docs/cangeq.md) · [发行说明](docs/releases/v2026.12.0-beta.3.md) · [变更记录](CHANGELOG.md)

## Architecture · v2026.12.0-beta.3

2026-12-29 UTC，维护者仅批准此实验性 Beta 在 A2=BLOCKED 时公开预发布。缺少可丢弃的 Windows 11 客户端，真实 GUI 安装、失败重试和新普通终端仍待验收。W1–W8 为 NOT RUN。[问题 #44](https://github.com/styayur/cangeq/issues/44) 保持开放。未获 Authenticode 签名。StableEligible=false，稳定 Latest 仍为 v2.6.0。

旧机在 Beta 3 解压目录中打开普通 PowerShell，运行 `.\cangeq-GUI.cmd -Capture`，保存审阅后的选择，另存 SHA-256。新机进入 Windows 11 桌面后，在同一版本的解压目录中运行 `.\cangeq-GUI.cmd -Restore`，导入方案，核对工作卷并审阅目录。软件安装与环境设置单独确认。勾选初始化可配置 Node.js、核验 npm、按需安装 pnpm 12 和通过 uv 配置 Python。新开普通 PowerShell 7 检查命令。个人文件、待发源码、WSL 数据和账户恢复手段仍须独立备份。

[桌面流程](docs/gui.md) · [重装操作单](docs/day-of.md) · [Architecture 说明](docs/releases/v2026.12.0-beta.3.md) · [验收证据](VALIDATION.md)

## 选择版本

| 下载 | 使用场景 | Windows 完整包 |
| --- | --- | --- |
| [Whinset v2.6.0 · 稳定版](https://github.com/styayur/cangeq/releases/latest) | 日常使用推荐，从 `Run.bat` 开始。 | `Whinset-v2.6.0.zip` |
| [cangeq v2026.12.0-beta.3 · Architecture](https://github.com/styayur/cangeq/releases/tag/v2026.12.0-beta.3) | 未签名实验性 Beta，支持方案传递和开发环境审阅。 A2=BLOCKED | `cangeq-v2026.12.0-beta.3-windows.zip` |
| [cangeq v2026.12.0-beta.2 · Stewardship](https://github.com/styayur/cangeq/releases/tag/v2026.12.0-beta.2) | 未签名 Beta，支持观察、比较和交接。 | `cangeq-v2026.12.0-beta.2-windows.zip` |
| [cangeq v2026.12.0-beta.1 · Genesis](https://github.com/styayur/cangeq/releases/tag/v2026.12.0-beta.1) | 体验源码预检、图形界面和工作空间布局。 | `cangeq-v2026.12.0-beta.1-windows.zip` |

Genesis 是**未签名预发布版**。[实机与专项验收 W1–W8](https://github.com/styayur/cangeq/issues/44) 尚未完成。先将 ZIP 的 SHA-256 与 `SHA256SUMS.txt` 对应行核对，再完整解压到新目录。保留旧版并备份设置。[校验步骤](docs/bootstrap.md)

## Stewardship · v2026.12.0-beta.2

使用 Stewardship 时，完整解压后，在普通 PowerShell 运行 `.\cangeq.ps1 inspect storage` 或 `.\cangeq-GUI.cmd -Steward`。先看[卷与容量](docs/inspect-storage.md)，再核对[待发源码和已结束任务](docs/projects-tasks.md)，最后[比较配置和交接](docs/stewardship.md)。默认离线，不自动删除。重装当天先读[操作单](docs/day-of.md)。交接包不能代替独立备份。

## 重装前核对源码

在 Genesis 解压目录中打开 PowerShell，将示例路径和引用替换为自己的项目与检查基线。使用健康的本地 Git 工作树和较新的 Git for Windows。

```powershell
.\cangeq.ps1 version -Json
.\cangeq.ps1 source-preflight -Project 'D:\work\example' -TargetVersion refs/remotes/origin/main -Json
```

[源码预检](docs/source-preflight.md)默认离线，只读检查项目。退出码为 0 时仍须检查 `Status`、`Issues` 和 `Evidence`。本地缓存的远端引用可能已过期。擦除任何数据前，请独立恢复项目、取回外部依赖并验证构建。报告请私下保存。

## 从新电脑开始

1. 完成 Windows 初始设置。部署软件需准备 Windows PowerShell 5.1、WinGet 1.8 或更高版本、网络和长期可用的非系统 NTFS 卷。先备份重要文件。
2. 双击 `Run.bat`，按 **2** 自选软件，按 **3** 查看日志，按 **Q** 退出。回车会直接部署当前选择。在 Genesis 中可先运行 `.\cangeq.ps1 plan -Json` 预览。
3. Genesis 用户可以用普通账户双击 `cangeq-GUI.cmd`。在 Architecture Beta 3 中请运行 `.\cangeq-GUI.cmd -Classic` 打开同一部署界面。叠加环境预设、调整软件勾选，再审阅位置、权限和警告。导入软件预设只改变勾选。准备好后再确认部署和协议。
4. 机器级操作按提示使用同一账户批准 UAC。安装后请核对实际验证结果与本地日志。

## 初始化目录和存储

在 Genesis 或 Beta 3 的经典部署界面中打开 **设置 → 工作空间**。选择磁盘和用途，编辑布局，预览后再确认。仅创建缺少的目录和父目录。目录冲突或卷身份变化时请先解决问题再重试。现有文件留在原位，可选归档介质可以离线。[目录示例与 CLI](docs/workspace.md)

应用目录默认为 `D:\apps`，状态目录为 `D:\data\whinset`，缓存位于 `D:\cache`。软件存储与工作空间布局分别配置。`whinset` 与 `cangeq` 共享设置和执行核心。升级后请重新生成并审阅计划，历史运行记录仍可查询。

## 风险与边界

普通 `apply` 会接受协议并开始安装。仅预览请用 `plan` 或 `apply -PlanOnly`。第三方安装器可能改动服务、启动项、注册表和 PATH，也可能写入系统盘。没有通用自动回滚。cangeq 不自动卸载软件、清除用户文件或强制重启。分享日志或快照前请检查个人路径与软件清单。

[使用手册](docs/README.zh-CN.md) · [图形界面](docs/gui.md) · [命令行](docs/cli.md) · [配置](docs/configuration.md) · [诊断与恢复](docs/recovery.md) · [架构](docs/script-boundaries.md) · [自动化](docs/agent-automation.md) · [安全模型](docs/security-model.md) · [验证](VALIDATION.md) · [历史发行](https://github.com/styayur/cangeq/releases)

[MIT](LICENSE) © 2026 styayur。第三方软件保留各自许可证，发行包不分发第三方安装器。
