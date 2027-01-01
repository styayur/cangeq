# cangeq 下载与构建

[稳定版](https://github.com/styayur/cangeq/releases/latest)仍为 Whinset v2.6.0。已发布文件、标签、签名、校验值及源码根目录中的历史 `beatwin.txt` 保留原样。[Architecture Beta 3](releases/v2026.12.0-beta.3.md) 为未签名预发布，真实 Windows 11 客户端安装、重试及新终端验收仍受阻。请将新版本解压到新目录，保留旧版供查询和恢复。升级前阅读[迁移指南](cangeq.md)，重新生成并审阅计划。

## 校验下载 / Verify the download

从同一次发行下载 ZIP 和 `SHA256SUMS.txt`。在下载目录运行以下命令，确认输出的文件名和 SHA-256 与清单中对应的一行一致。缺失或不匹配时停止。可选引导文件和验收矩阵也应按清单分别核对。

Download the ZIP and `SHA256SUMS.txt` from the same release. Compare the filename and SHA-256 below with the matching line in the list. Stop on a missing entry or mismatch. Check the optional bootstrap and acceptance matrix separately. [Architecture Beta 3 / 安装](releases/v2026.12.0-beta.3.md)

以下以 Beta 3 为例。核对其他版本时，把文件名换成该次发行的实际名称。

This example uses Beta 3. Substitute the exact archive name if you chose a different release.

```powershell
Get-FileHash -Algorithm SHA256 -LiteralPath .\cangeq-v2026.12.0-beta.3-windows.zip
Get-Content -LiteralPath .\SHA256SUMS.txt
```

## 从本地源码构建

在干净副本的项目根目录运行以下命令。需要 PowerShell 5.1 或 7 及 Python 3。请使用源码树外的新目录或空目录，路径中不能有重解析点。构建会拒绝覆盖已有输出。

```powershell
. ./src/Whinset/00-Constants.ps1
$tag = 'v' + $script:WhinsetVersion
$out = Join-Path $env:TEMP ('cangeq-' + [guid]::NewGuid().ToString('N'))
$bundle = ./scripts/Build-Release.ps1 -Version $tag -AssetSuffix '-windows' -LocalBundle -OutputDirectory $out
Get-FileHash -LiteralPath $bundle.ArchivePath -Algorithm SHA256
Get-Content -LiteralPath $bundle.SumsPath
```

`-LocalBundle` 不生成下载入口。构建脚本固定 ZIP 内文件顺序、文本编码和时间戳，并自动运行 `tests/Verify-CalVerBundle.py`。检查项包括 ZIP 内的 `cangeq-release.json`、新旧命令、模块清单、目录清单、说明和验收矩阵。旧的 `Verify-LightBundle.py` 另行核查历史便携测试证据。

## 版本与发行

`src/Whinset/00-Constants.ps1` 的 `WhinsetVersion` 是产品版本来源。修改它时同步更新 `src/Whinset.psd1` 的三段数字 `ModuleVersion`、软件目录和 Foundation 的完整产品版本，并新增对应的 `docs/releases/v<版本>.md` 与 `docs/acceptance/windows-v<版本>.json`。计划、设置、状态和事件协议独立版本化。

- 发行月按 UTC 计算。标签使用 `vYYYY.M.MICRO`，月份不补零，同月从 0 开始递增。例如 `v2026.12.0`、`v2026.12.1`、`v2027.1.0`。
- 预发布在下一目标版本后加 `-beta.N` 或 `-rc.N`，每个通道从 1 开始。按数字比较，同一数字核心的顺序为 beta、rc、正式版。历史 2.x、3.x 保持旧标识。测试可运行 `pwsh -NoProfile -File ./tests/Run-CalVerTests.ps1`。
- 未发布候选跨月时按实际发行月重新编号、构建并验证。发行流程检查 UTC 月份、已发行版本序列和标签提交。历史版本仍能在其原始源码上重现。预发布不接管 Latest。正式版仍需独立审阅验收矩阵和发行资格。

## 下载入口与校验

Beta 发行包使用 `cangeq-v2026.12.0-beta.3-windows.zip` 这样的名称，RC 和正式包默认省略 `-windows`。实际文件名以对应发行的 `SHA256SUMS.txt` 为准。仅在一次性发行副本中使用 `-WriteBootstrap -VerifyBootstrap`，该命令重写副本根目录中的 `beatwin.txt`。流水线用相同后缀构建两次，核对 ZIP、下载脚本和校验清单后继续原有来源验证。

使用已发布版本时，先独立核对下载来源和 SHA-256。生成的 `beatwin.txt` 只下载指定标签的指定 ZIP，解压前校验 SHA-256，加载入口前核对 cangeq 归档身份。默认 `plan` 只生成计划。切换到 `apply` 表示接受协议，脚本会重新生成计划，传入这次生成的 `ReviewHash` 并开始执行。若需绑定先前人工审阅的摘要，请用[命令行](cli.md)显式传入 `-ExpectedReviewHash`。本地构建、校验通过与实机验收、签名和正式发行资格分别记录。
