# 观察环境与估算空间 / Inspection and capacity

适用于 Stewardship Beta 2 和 Architecture Beta 3。Beta 2 的 `inspect` 会跳过 E 盘。Beta 3 不再按该盘符排除，默认检查本地固定卷和可移动卷。指定 `CANGEQ_ACCESS_BINDINGS` 时仅允许已核实的绑定。请先断开不宜访问的设备，参见[访问范围](../SECURITY.md#architecture-profiles)。完整解压后在包目录以普通账户打开 Windows PowerShell 5.1 或 PowerShell 7。下文路径均为合成示例，请先选择健康的本地目录。检查前暂停编辑与同步。不要在故障设备上试扫。

## 先做低成本观察

~~~powershell
.\cangeq.ps1 inspect -Share -Json
.\cangeq.ps1 inspect storage -Json
.\cangeq.ps1 inspect software -Json
.\cangeq.ps1 inspect runtimes -Json
.\cangeq.ps1 inspect startup -Json
.\cangeq.ps1 inspect workspace -Json
.\cangeq.ps1 snapshot -OutputPath 'D:\reports\before.json'
~~~

`inspect` 默认覆盖五项。`snapshot` 生成相同结构的私有观察，可供[比较和交接](stewardship.md)。只读入口从本地登记、环境和文件属性读取元数据，不启动安装引擎、WinGet、发现的程序或提权流程，不写常规会话日志。默认仅输出到终端。显式 `-OutputPath` 仅在已有目录新建 JSON，需在受查目录之外，不覆盖旧报告，不穿越链接。不读取个人文档正文、会话或发行包之外的程序代码。Windows 自身可能记录进程、CIM 服务活动和文件访问。

| 分项 | 如何解读 |
| --- | --- |
| storage | 仅看带盘符的本地固定卷及可移动卷，以当前分区对应设备。`VolumeId` 与 `DiskId` 是底层标识的摘要。先比标识再比盘符，盘号仅用于当次关联。虚拟存储、复杂映射、缺失身份等保持待确认。未挂载的盘不会凭空出现，请核对已保存的 `Binding`、`Role` 及旧快照。历史事件及盘号都不能诊断损坏。 |
| workspace | 展示按设置或旧变量解析的目录角色、已知用户文件夹、WSL 登记和已知虚拟盘位置、当前与持久的配置指针。`Defaults` 仅表示默认布局。`Partial` 可能为链接或云占位符，目标未跟随。 |
| software | 当前用户、机器及 32 位卸载登记，已有 WinGet 标识和当前用户 Appx 包登记。`CatalogHints` 来自现有产品目录，不能证明安装来源。重名候选保留供审阅。不要把各来源记录数相加作为安装总数。 |
| runtimes | `Machine`、`User`、`Process` 保留 PATH 顺序。`Resolution`、`Manager` 只看目录下首个可见 EXE 候选。`Persistent` 依次使用机器和用户路径。别名、链接、脚本、启动配置及进程注入会改变结果。请在平常使用的终端单独验证。 |
| startup | 可见 Run、RunOnce 项的摘要、启动文件夹条目和计划任务状态。不会运行或解析快捷方式，不导出命令行。 |

`cangeq.inspect/1` 包括 `CollectorVersion`、`StartedUtc`、`EndedUtc`、`Privilege`、`Scope`、`Sources`、`Exclusions`、`Units`、`Rows` 和 `Volumes`。`Observed` 已观察，`Missing` 范围内缺失，`Denied` 无权，`Partial` 部分可见，`NotRun` 未执行，`Offline` 离线，`Error` 查询失败。`Reason` 给出线索，未知量为空。来源状态仅反映本次采样范围。受限账户可能看不到其他用户的任务和软件。`-Share` 只保留来源统计和覆盖范围，无法用于交接。私有报告含路径、软件和身份摘要，请保存于受限位置。

## 分析选定目录

~~~powershell
.\cangeq.ps1 capacity scan -Root 'D:\work\sample' -MaxDepth 12 -MaxEntries 100000 -MaxSeconds 60 -OutputPath 'D:\reports\scan1.json'
.\cangeq.ps1 capacity scan -Root 'D:\work\sample' -OutputPath 'D:\reports\scan2.json'
.\cangeq.ps1 capacity compare -Before 'D:\reports\scan1.json' -After 'D:\reports\scan2.json' -Json
.\cangeq.ps1 capacity scan -InputPath 'D:\reports\roots.json' -CancelPath 'D:\reports\stop.json' -Json
~~~

`roots.json` 可指定最多 64 个根和 128 个任务归属。每个任务目录须位于指定根之内。父子目录和重复根只扫一次。子任务优先于父任务。

~~~json
{"Roots":["D:\\work\\sample","D:\\scratch\\demo"],"Tasks":[{"Id":"draft","Path":"D:\\scratch\\demo"}]}
~~~

扫描使用一个工作线程串行读取元数据，深度 0–64，条目 1–5,000,000，秒数 1–1800。前三个示例参数是默认值。首次扫描加载包内 C# 辅助代码。在 Windows PowerShell 5.1 中 `Add-Type` 可能调用系统编译器并使用临时文件，PowerShell 7 通常在内存编译。`inspect` 不依赖该步骤。扫描时可在图形界面观察进度并取消，或在另一窗口新建上例的 `stop.json` 空文件。取消不会中断已在等待的系统 I/O，检查到取消后会返回部分结果。再次运行请指定新的取消路径。

`cangeq.capacity/1` 中 `Entries` 是已遍历条目，`LastDirectory`、`StopReason`、`Skipped` 和前 100 个 `Gaps` 用于定位未覆盖部分。缩小到有疑问的子目录再查。最多保留 1,024 个细分组和一个合并组，硬链接去重表最多 65,536 项。超过限制时标记 `Partial`。仅比较同权限、同深度、同卷身份、同根目录、按时间先后完成的快照。

- `LogicalBytes` 是已观察的文件长度。`AllocatedBytes` 是 Windows 返回的分配量。稀疏及压缩文件另外读取压缩大小，硬链接按卷与文件 ID 去重，归入首次遇到的分组。文件在扫描时变化可能影响结果。未统计目录元数据、替代数据流及系统去重影响。
- `VolumeSpace` 为卷上当前可用量。`SingleLinkBytes` 仅表示未观察到其他硬链接的分配量。共享内容、占用句柄和实际保留决定尚未核实，所以 `EstimatedReclaimableBytes` 留空。目录按分配量排序，任务汇总在 `TaskUsage`。目录类别只由名称提示，不提供清理授权。
- 网络路径、策略禁止的卷、重解析点、回调占位文件、会话目录和无法确认的对象不会继续读取。遇到异常、取消或预算耗尽，请把已有数值当作已观察的部分。不要推算未扫描部分或自动清理。

## 试算目标容量

~~~powershell
.\cangeq.ps1 capacity budget -InputPath 'D:\reports\budget.json' -Json
~~~

`budget.json` 样例，单位字节。

~~~json
{"DataBytes":50,"DownloadBytes":2,"UnpackBytes":3,"ParallelBuildBytes":10,"RollbackBytes":20,"ReserveBytes":15,"AvailableBytes":90}
~~~

各项填互不重叠且需在同一目标卷同时存在的新增数据、下载、解压、并行构建、回退副本、预留空间和现有可用量。已在目标卷上原地保留的数据不重复加入。跨卷复制时，一份硬链接或稀疏文件可能展开成多份完整文件，应按目标存储实际方式保守估算。样例峰值为 100 字节，缺口为 10 字节。省略可用量返回 `Unknown`。不能抵扣拟回收空间。

## English

Run the commands above in the extracted Beta 2 or Beta 3 directory as a standard Windows user. Replace synthetic paths with healthy local directories. Stewardship Beta 2 skips drive E during inspection. Architecture Beta 3 checks local fixed and removable drives by default, including E if present. Disconnect unsafe devices first. With `CANGEQ_ACCESS_BINDINGS` only verified bindings are allowed. Offline `inspect` reads local registration, PATH candidates, task metadata and drive mappings. It never executes a discovered program. A process hit does not prove availability in an ordinary terminal. Keep full reports private. `-Share` suppresses identities and paths. Only `-OutputPath` creates a report, in an existing directory outside the observed roots.

`capacity scan` enumerates only selected directories, serially, without reading file contents. Windows PowerShell 5.1 may use the system compiler and temporary files to load the scanner. Use GUI cancellation or create the specified fresh cancellation marker while scanning. Review `Gaps` and `StopReason` and retry narrower roots. Shared links count once when identifiable. Allocated and logical bytes describe observed files. Reclaimable space remains unknown. Directory names are hints only. Never infer permission to remove data.

`capacity compare` requires two complete scans with matching depth, identities, permissions and roots. `capacity budget` uses non-overlapping additional destination bytes including concurrent temporary work, rollback and reserve. The sample predicts a shortfall of ten bytes. Allow for links and sparse files expanding during migration. No command installs, moves or removes files.

[CLI](cli.md) · [工作空间 / Workspace](workspace.md) · [版本变化 / History](../CHANGELOG.md)
