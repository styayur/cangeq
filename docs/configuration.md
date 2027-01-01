# 配置

Architecture Beta 3继续使用 SchemaVersion 1。可选 `Storage.Policy.PackageDirectories` 是目录中支持 Apps 位置请求的软件键与相对目录组成的字符串数组，例如 `["Notepad3=Editors\\Notepad3"]`。拒绝绝对路径、路径穿越、保留名和重叠。Rustup 保留工具管理逻辑。`ArtifactSources` 默认空数组，旧路径不能触发主动扫描。

`cangeq.portable/1` 是有大小限制的选择快照。`cangeq.workstation/1` 只带相对偏好。现机重新建立设置、绑定和计划。指定方案可用进程变量 `CANGEQ_PROFILE_PATH` 配合 `-Restore`。独立摘要可用 `CANGEQ_PROFILE_DIGEST`。`CANGEQ_PREVIEW_ONLY=1` 仅在明确指定方案的恢复入口中提供无扫描、无写入的浏览模式。

cangeq 同时识别 `CANGEQ_*` 与旧 `WHINSET_*` 用户配置项。同一项的新旧变量非空且值不一致时停止，不迁移历史路径。详见[新旧标识对照](cangeq.md)。

普通用户在 `Run.bat` 中选择软件即可。2.5.1 将目录、软件选择和开发环境选项保存在一份 `settings.json` 中；本页供需要明确配置来源或维护兼容脚本时查阅。

## 配置来源

普通桌面入口和未显式使用旧 `-DataRoot` 的 CLI 按以下顺序读取：

1. 显式 `-SettingsPath` 指定的完整设置。
2. `CANGEQ_STORAGE_CONFIG` 或 `WHINSET_STORAGE_CONFIG` 指向的受管配置；旧 `storage.json` 指针会优先寻找同目录的完整 `settings.json`。
3. 默认 State 目录（`D:\data\whinset`）下的 `settings.json`。
4. 只有旧配置时，读取 `storage.json`，并合并 `development.json` 中保存的软件选择。
5. 尚无保存配置时，使用随包的 `config/genesis.json`。

已有完整合法的 `settings.json` 是权威来源，即使旧 `storage.json` 中的重复布局不同，也不要求两者同步。旧文件只作兼容输入，保留原样；真正执行目录或环境配置时才保存完整设置，查看菜单或计划不会迁移文件。初始化目录不会把完整软件选择覆盖成内部安装阶段的子集。

显式设置、已经保存的设置损坏或绑定的磁盘不匹配时报告实际错误；不会静默改用 C 盘或另一套默认目录。`Bindings` 记录卷身份（盘符对应的实际磁盘），执行时仍检查它与目标目录。

`WHINSET_STORAGE_CONFIG` 在配置完成后指向 `settings.json`。开发终端、受管 uv 及相关命令同时兼容新完整设置与旧纯存储布局；uv 缓存继续遵守非 C 盘路径。

## 软件选择

`Selection.Packages` 使用软件目录中的 Key（唯一软件标识）。默认六项保持为 `Notepad3`、`SevenZip`、`Git`、`GitHubCLI`、`fnm`、`uv`。

`ConfigureEnvironment` 控制开发环境初始化，`PythonVersion` 指定 uv 管理的 Python 版本，`SkipCondaInit` 控制是否跳过 conda 终端初始化。桌面自选及正常 CLI 执行的完整选择随设置保存，下次可直接继续使用。

界面支持编号、完整显示名称和 Key；CLI 的 `-Package` 支持 Key 或精确包 ID。显式 `-Package`、`-Group` 或 `-Profile` 覆盖保存的选择，其他显式参数也优先，包括 `-ConfigureEnvironment:$false`。`-Profile Minimal` 选择 Notepad3 和 7-Zip；`-Profile Custom` 用于明确指定清单。

## 机器可读 Schema 与预设（3.0.0-beta.1）

- 随包提供 `config/settings.schema.json`（JSON Schema Draft 2020-12，`additionalProperties: false`）。顶层只允许四个键：`SchemaVersion`（常量 1）、`Storage`、`Selection`（前三个必填）、可选 `ArtifactSources`。
- `Selection` 必须完整包含 `Packages`（非空、去重，键名匹配 `^[A-Za-z0-9][A-Za-z0-9._+-]*$`）、`PythonVersion`（如 `3.13` 或 `3.15.1`）、`ConfigureEnvironment`（布尔）与 `SkipCondaInit`（布尔）；多写自定义键会被拒绝。
- 在解压目录使用 PowerShell 7.4 或更高版本，可用 `Get-Content -Raw .\config\genesis.json | Test-Json -Schema (Get-Content -Raw .\config\settings.schema.json)` 校验示例结构。检查自己的设置时，把 `genesis.json` 的路径换成实际文件。Windows PowerShell 5.1 无 `Test-Json`，直接由运行时校验器（`ConvertTo-WhinsetGenesisSettings`）或 `plan -SettingsPath <文件> -Json` 校验。
- Schema 只约束 JSON 结构；路径不能落在 C 盘/盘根/UNC、`..` 或 ADS、保留设备名、尾随点/空格或首尾空白，10 个角色目录嵌套与 `ProtectedPaths` 分离，`Bindings` 卷身份与当前磁盘匹配等规则仍由运行时强制。**Schema 通过不代表运行时一定通过。**
- 经典部署界面导出的软件预设只包含 `SchemaVersion` 和 `Packages`，导入仅改变勾选。`-SettingsPath` 需要完整配置，请从设置页导出，核对目标机器卷身份后运行 `.\cangeq.ps1 plan -SettingsPath .\settings.json -Json` 审阅。

## 目录与旧接口

`Storage.Roots` 声明 Apps、Runtime、Tools、Data、Cache、Temp、Projects、State、Artifacts、Cli，默认路径见 [README](../README.md#软件在哪里数据在哪里)。目录按实际需要创建，已经识别的软件保留现有位置。

`Storage.Policy.ProtectedPaths` 默认保护 `D:\user` 和 `D:\driver`。`SystemInstallExceptions` 保留作兼容字段；普通 SplitRoots 布局（分开声明应用、缓存等目录）安装 Chrome 等原生软件无需填写例外。

显式 `-DataRoot D:\OldWhinset` 继续使用旧 Programs、Runtime、Cache、Tools、Projects、Temp、State、Whinset 布局及其严格安装策略；`-AllowSystemInstall` 留作旧接口使用。`WHINSET_DATA_ROOT` 等旧环境入口继续兼容。`-SettingsPath` 不与 `-DataRoot` 或内联 `-Storage` 同用，`config/reinstall.json` 留给旧向导。

## 软件目录规则

`config/packages.json` 保持 `SchemaVersion: 2`（配置结构的版本）。精确软件身份、依赖和安装属性仍在这里；每项可选的 `Deployment` 集中声明：

| 字段 | 用途 |
| --- | --- |
| `LocationRole` | `Apps`、`Tools` 或使用厂商安装器的 `Native` |
| `Subdirectory` | 受管安装目标的相对子目录；Native 留空 |
| `Executable` | 指定目录安装后的可执行文件检查依据 |
| `Discovery` | 已有文件、产品标识和注册表的识别规则 |

旧 schema 2 目录缺少这些可选扩展时仍能读取；已提供的规则会校验。顶层可选 `ExistingApplications` 保存 Geek 等只需识别的软件信息，不为它增加安装任务。`config/foundation.json` 继续保存固定材料的来源和摘要。

自定义目录可用 `plan -ConfigPath` 查看，正常执行使用包内受信任目录。风险与执行边界集中在 [README](../README.md#风险与适用边界)。
