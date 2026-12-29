# cangeq Foundation

Foundation 处理固定材料和独立基础工具，与主流程共用 `config/genesis.json` 的目录设置。

| 内容 | 默认位置 |
| --- | --- |
| WUTNet 脚本 | `D:\apps\tools\WUTNet\whut-net.ps1` |
| Foundation 状态 | `D:\data\whinset\Foundation` |
| 校验后的材料 | `D:\cache\whinset\artifacts` |

普通用户可在 `Start-cangeq.cmd` 的自选列表中选择 WUTNet、Clash Verge、Bitwarden 或 PowerShell 7。选 WUTNet 不会自动增加其他软件；混合选择中的普通软件失败后，独立的 WUTNet 部署仍会继续。

## 命令

```powershell
.\cangeq.ps1 foundation plan -Package WUTNet
.\cangeq.ps1 foundation apply -Package WUTNet
.\cangeq.ps1 foundation doctor
.\cangeq.ps1 foundation fetch -Package WUTNet -ArtifactDirectory F:\setup\whinset
.\cangeq.ps1 update check
```

`fetch` 把固定材料下载到指定目录；`genesis prepare` 可复制材料到本机并生成手动接续文件。已核实的介质可作为来源或材料存放位置，不成为日常运行依赖。当前固定版本、文件大小和 SHA-256（检查文件内容是否一致的摘要）在 [config/foundation.json](../config/foundation.json)。

未指定软件的 Foundation 预设为 PowerShell7、ClashVerge、Bitwarden；显式 WHUT 预设再加 WUTNet。默认六项开发软件使用主流程，不由这些预设隐式添加。

WUTNet 更新只替换已识别的旧版本；Clash 和 Bitwarden 使用原生更新流程。`foundation repair` 提供当前用户 App Installer 注册恢复入口。登录、网络、系统位置等适用边界集中在 [README](../README.md#风险与适用边界)，准备与接续步骤见 [使用指南](GENESIS.zh-CN.md)。
