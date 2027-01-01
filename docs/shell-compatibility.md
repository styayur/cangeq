# 终端入口

桌面入口固定使用 Windows 自带的 PowerShell 5.1。CLI（命令行接口）可由 `cangeq.ps1`、`cangeq.cmd` 或实验性 `cangeq.sh` / `cangeq.nu` 调用同一引擎。对应的 `whinset` 入口保持兼容。

```powershell
.\cangeq.ps1 version -Json
.\cangeq.ps1 plan -Package Git,uv -Json
```

示例只查看版本并生成计划。普通 `apply` 会接受协议并开始安装。`-Json` 只在标准输出返回 JSON，调用者同时检查进程退出码。多项软件可用逗号分隔；有空格的路径按所在终端的规则加引号。

`tests/Run-ShellTests.ps1` 用真实子进程检查参数、中文路径、JSON 和退出码。Windows 验证入口是 `scripts/Test-GenesisWindows.ps1`；当前版本的实测范围见 [README](../README.md) 和 [验证记录](../VALIDATION.md)。
