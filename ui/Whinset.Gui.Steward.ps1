#requires -Version 5.1
# Registration data is fixed at build time. Only command-specific fields enter the worker.
$script:StewardAreas = [ordered]@{
    'Observation|环境观察' = @(
        'inspect all|Full snapshot|环境快照|Share'
        'inspect storage|Volumes and roles|卷与存储角色|Share'
        'inspect software|Software sources|软件来源|Share'
        'inspect runtimes|Runtimes and PATH|运行时与 PATH|Share'
        'inspect startup|Startup and tasks|启动项与计划任务|Share'
        'inspect workspace|Known folders|工作目录|Share'
    )
    'Capacity|空间分析' = @(
        'capacity scan|Scan selected folders|扫描指定目录|Root InputPath MaxDepth MaxEntries MaxSeconds'
        'capacity compare|Compare two scans|比较两次扫描|Before! After!'
        'capacity budget|Migration budget|迁移预算|InputPath!'
    )
    'Projects|项目源码' = @(
        'projects discover|Discover projects|发现项目|Root InputPath'
        'projects inspect|Inspect changes|检查改动|Root InputPath Filter'
        'projects verify|Verify public targets|核验公开目标|InputPath! Online Filter'
        'projects recovery-plan|Review recovery|审阅恢复计划|Root InputPath Filter'
    )
    'Tasks|任务复核' = @(
        'tasks list|Review tasks|检查任务|StatePath! Id Filter'
        'tasks register|Register from file|从文件登记|StatePath! InputPath!'
        'tasks preview|Preview retirement|预览退役影响|StatePath! Id! Filter'
        'tasks advance|Confirm one step|确认下一步|StatePath! Id! Online'
    )
    'Changes|配置漂移' = @(
        'diff|Compare snapshots|比较快照|Before! After! Policy'
        'reconcile plan|Check approved settings|对照期望配置|Policy! Current'
    )
    'Reinstallation|重装交接' = @(
        'handoff impact|Assess impact|评估影响|Scenario Before! Requirements ProjectsPath'
        'handoff export|Export private handoff|导出私有交接包|Scenario Before! Requirements ProjectsPath'
        'handoff import|Check and import|校验并导入|Bundle! After'
        'handoff report|Review readiness|审阅就绪证据|Bundle! After'
        'handoff record|Record a checkpoint|记录验收阶段|Bundle! After! Checkpoint ReviewPath'
    )
}
$script:StewardFields = @{
    Root='Folder (or use JSON)|选定目录（或使用 JSON）'
    InputPath='Input JSON|输入 JSON'
    StatePath='Task state JSON|任务状态 JSON'
    Id='Task ID|任务 ID'
    Before='Baseline JSON|基线 JSON'
    After='New observation JSON|新观察 JSON'
    Current='Snapshot (blank for live)|快照（留空则现场观察）'
    Scenario='Impact scope|影响范围'
    Checkpoint='New checkpoint|新阶段'
    Bundle='Handoff JSON|交接包 JSON'
    Policy='Approved settings JSON|期望配置 JSON'
    Requirements='Requirements JSON|工作流要求 JSON'
    ProjectsPath='Project report JSON|项目报告 JSON'
    ReviewPath='Review JSON|复核 JSON'
    MaxDepth='Depth limit|深度上限'
    MaxEntries='Entry limit|条目上限'
    MaxSeconds='Time limit (s)|时间上限（秒）'
    Online='Allow GitHub access for listed public projects|允许联网核验清单内的公开项目'
    Share='Redacted summary only|仅输出脱敏摘要'
    Filter='Show|筛选'
    OutputPath='New report JSON|新建报告 JSON'
}
$script:StewardChoices = @{
    Scenario=@('SystemVolume:Keep data volume|保留资料卷','WholeDisk:Entire system disk|整个系统物理盘')
    Checkpoint=@('T1','T2','T3','T4','T5','T6','T7','Day7','Day30')
    Filter=@(':All projects and tasks|全部','Pending:Pending changes|待发增量','Excluded:Excluded from migration|可排除迁移')
}
$script:StewardTips = @(
    'Local, offline, no installation. Start here to create a baseline.|仅观察本地环境，离线运行。先在此生成基线。'
    'Use a healthy folder or a JSON manifest. Size is not a promise of free space.|指定健康目录或 JSON 清单。占用空间不等于可释放空间。'
    'Choose a folder or list specific refs and inputs in a manifest. Review gaps even on success.|选目录或在清单中指定目标引用和必要输入。成功生成报告后仍要核对缺口。'
    'State is separate from project files. A completed task may still contain unique work.|任务状态独立保存。已结束任务仍可能有独有成果。'
    'Review discrepancies and evidence. No fixes are applied.|核对差异及证据。不会自动修改配置。'
    'Use a baseline from the old system. Keep independent backups of all important files.|选取旧机基线。重要文件必须另有独立备份。'
)

function Get-StewardLabel([string]$Pair) {
    $parts=$Pair.Split('|')
    if ($script:Desk.Zh -and $parts.Count -gt 1) { return $parts[1] }
    return $parts[0]
}

function Set-StewardSelection {
    $d=$script:Desk
    $d.Updating=$true
    $d.Action.Items.Clear()
    foreach ($item in $script:StewardAreas[@($script:StewardAreas.Keys)[$d.Area.SelectedIndex]]) {
        $name=$item.Split('|')
        [void]$d.Action.Items.Add((Get-StewardLabel "$($name[1])|$($name[2])"))
    }
    $d.Action.SelectedIndex=0
    $d.Updating=$false
    Set-StewardForm
}

function Set-StewardForm {
    $d=$script:Desk
    $definition=$script:StewardAreas[@($script:StewardAreas.Keys)[$d.Area.SelectedIndex]][$d.Action.SelectedIndex].Split('|')
    $d.Verb=$definition[0]
    $d.Hint.Text=Get-StewardLabel $script:StewardTips[$d.Area.SelectedIndex]
    $d.Form.Children.Clear()
    $d.Fields=@{}
    $d.Required=@()
    $d.StateWrite=$d.Verb -in 'tasks register','tasks advance'
    $d.WriteNotice.Text=if ($d.StateWrite) {
        Get-StewardLabel 'Changes the selected task state. No files are removed.|会更新指定的任务状态，不会移除文件。'
    } else {
        Get-StewardLabel 'Use a new absolute path outside the scan. Reports are private. * Required|私有报告请填扫描范围外的新绝对路径。* 必填'
    }
    $fields=$definition[3].Split(' ',[StringSplitOptions]::RemoveEmptyEntries)
    $target=if ($d.Verb -in 'handoff record','handoff export') {'OutputPath!'} else {'OutputPath'}
    if (!$d.StateWrite) { $fields+=$target }
    foreach ($field in $fields) {
        $key=$field.TrimEnd('!')
        $label=Get-StewardLabel $script:StewardFields[$key]
        if ($key -eq 'InputPath' -and $d.Verb -eq 'capacity budget') { $label=Get-StewardLabel 'Budget JSON|预算 JSON' }
        if ($key -eq 'InputPath' -and $d.Verb -eq 'tasks register') { $label=Get-StewardLabel 'Task description JSON|任务说明 JSON' }
        if ($field.EndsWith('!')) { $d.Required+=$key; $label+=' *' }
        if ($key -in 'Online','Share') {
            $control=[Windows.Controls.CheckBox]::new()
            $content=[Windows.Controls.TextBlock]::new()
            $content.Text=$label
            $content.TextWrapping='Wrap'
            $control.Content=$content
            $control.Margin='0,10,0,3'
        } else {
            $caption=[Windows.Controls.TextBlock]::new()
            $caption.Text=$label
            $caption.TextWrapping='Wrap'
            $caption.Margin='0,8,0,3'
            [void]$d.Form.Children.Add($caption)
            if ($script:StewardChoices.ContainsKey($key)) {
                $control=[Windows.Controls.ComboBox]::new()
                foreach ($choice in $script:StewardChoices[$key]) {
                    $parts=$choice.Split(':')
                    $entry=[Windows.Controls.ComboBoxItem]::new()
                    $entry.Tag=$parts[0]
                    $entry.Content=Get-StewardLabel $parts[-1]
                    [void]$control.Items.Add($entry)
                }
                $control.SelectedIndex=0
            } else {
                $control=[Windows.Controls.TextBox]::new()
                $control.ToolTip=$label
            }
        }
        [Windows.Automation.AutomationProperties]::SetName($control,$label)
        $d.Fields[$key]=$control
        [void]$d.Form.Children.Add($control)
    }
    $d.Run.Content=if ($d.StateWrite) {Get-StewardLabel 'Review and save|核对并保存'}
        elseif ($d.Verb -in 'handoff record','handoff export') {Get-StewardLabel 'Create handoff|生成交接包'}
        else {Get-StewardLabel 'Run check|开始检查'}
    $d.Heading.Text=$d.Action.SelectedItem
    $d.Summary.Text=Get-StewardLabel 'Ready. Choose inputs, then run a check. Press i for file formats.|就绪。填写输入后开始检查。按 i 查看文件格式。'
    $d.Find.Clear()
    $d.Guide=$false
    $d.Items=@()
    $d.Rows.ItemsSource=$null
    $d.Drawer.IsExpanded=$false
    $d.Details.Clear()
    $d.Count.Text=''
}

function Set-StewardLanguage {
    $d=$script:Desk
    $d.Updating=$true
    $area=[Math]::Max(0,$d.Area.SelectedIndex)
    $action=[Math]::Max(0,$d.Action.SelectedIndex)
    $oldFields=$d.Fields
    $d.Area.Items.Clear()
    foreach ($label in $script:StewardAreas.Keys) { [void]$d.Area.Items.Add((Get-StewardLabel $label)) }
    $d.Language.Content=if ($d.Zh) { 'English' } else { '简体中文' }
    $d.Info.ToolTip=Get-StewardLabel 'Inputs and offline help|输入与离线帮助'
    [Windows.Automation.AutomationProperties]::SetName($d.Info,$d.Info.ToolTip)
    $d.Safety.Text=Get-StewardLabel 'Advisory only. No cleanup, installation or restart. A handoff cannot replace a backup.|仅供复核。不会清理、安装或重启。交接清单不能替代备份。'
    $d.AreaLabel.Text=Get-StewardLabel 'Workspace|工作空间'
    $d.ActionLabel.Text=Get-StewardLabel 'Action|操作'
    $d.FindLabel.Text=Get-StewardLabel 'Filter|筛选'
    foreach ($key in 'Area','Action','Find') {
        [Windows.Automation.AutomationProperties]::SetName($d[$key],$d[$key+'Label'].Text)
    }
    $d.Cancel.Content=Get-StewardLabel 'Cancel|取消'
    $d.Drawer.Header=Get-StewardLabel 'Evidence · select text to copy|证据详情 · 可选中复制'
    $d.Rows.Columns[0].Header=Get-StewardLabel 'Item|项目'
    $d.Rows.Columns[1].Header=Get-StewardLabel 'Status|状态'
    $d.Rows.Columns[2].Header=Get-StewardLabel 'Finding / action|发现与下一步'
    $d.Area.SelectedIndex=$area
    Set-StewardSelection
    $d.Action.SelectedIndex=$action
    if ($oldFields) {
        foreach ($key in $oldFields.Keys) {
            $control=$d.Fields[$key]
            if ($control -is [Windows.Controls.TextBox]) { $control.Text=$oldFields[$key].Text }
            elseif ($control -is [Windows.Controls.ComboBox]) { $control.SelectedIndex=$oldFields[$key].SelectedIndex }
            elseif ($control -is [Windows.Controls.CheckBox]) { $control.IsChecked=$oldFields[$key].IsChecked }
        }
    }
}

function Get-StewardFormValues {
    $d=$script:Desk
    $words=$d.Verb.Split(' ')
    $options=@{Command=$words[0]}
    if ($words.Length -gt 1) { $options.Action=$words[1] }
    foreach ($key in $d.Fields.Keys) {
        $control=$d.Fields[$key]
        if ($control -is [Windows.Controls.TextBox]) { $value=$control.Text.Trim() }
        elseif ($control -is [Windows.Controls.ComboBox]) { $value=$control.SelectedItem.Tag }
        else { $value=$control.IsChecked }
        if ($value) {
            $name=switch ($key) {
                'Current' {'After'}
                {$_ -in 'Bundle','Policy','Requirements'} {'InputPath'}
                default {$key}
            }
            $options[$name]=$value
        } elseif ($key -in $d.Required) {
            [void]$control.Focus()
            throw ((Get-StewardLabel 'Required field · |必填项 · ')+(Get-StewardLabel $script:StewardFields[$key]))
        }
    }
    if ($d.Fields.ContainsKey('Root') -and [bool]$options.Root -eq [bool]$options.InputPath) {
        throw (Get-StewardLabel 'Choose either a folder or an input JSON.|请在目录和输入 JSON 中选一项填写。')
    }
    return $options
}

function Update-StewardRows {
    $d=$script:Desk
    $query=$d.Find.Text.Trim()
    if (!$query) { $matchesNow=@($d.Items) }
    else {
        $matchesNow=@(foreach ($row in $d.Items) {
            if ("$($row.Name) $($row.Status) $($row.Next)".IndexOf($query,[StringComparison]::OrdinalIgnoreCase) -ge 0) { $row }
        })
    }
    $d.Count.Text="$($matchesNow.Count) / $($d.Items.Count)"
    $d.Rows.ItemsSource=$matchesNow
    $d.Rows.SelectedIndex=if ($matchesNow.Count) {0} else {-1}
    if (!$matchesNow.Count) { $d.Details.Clear() }
}

function Show-StewardResult {
    param($Report)
    $d=$script:Desk
    $d.Summary.Text=$Report.Summary
    if ($d.Request.OutputPath) { $d.Summary.Text+="  $(Get-StewardLabel 'Saved|已保存') $($d.Request.OutputPath)" }
    $d.Items=@($Report.Items)
    if (!$d.Items.Count) { $d.Summary.Text+='  '+(Get-StewardLabel 'No matching rows.|没有匹配项。') }
    Update-StewardRows
}

function Start-StewardWork {
    $d=$script:Desk
    if ($d.Job) { return }
    try {
        $options=Get-StewardFormValues
        if ($d.StateWrite) {
            $prompt=(Get-StewardLabel 'Update task state?|确认更新任务状态？')+"$([Environment]::NewLine)$($d.Verb) $($options.Id)$([Environment]::NewLine)$($options.StatePath)$([Environment]::NewLine)$($options.InputPath)"
            if ([Windows.MessageBox]::Show($d.View,$prompt,'cangeq','YesNo','Question','No') -ne 'Yes') { return }
        }
        $d.Items=@()
        $d.Find.Clear()
        Update-StewardRows
        $d.Drawer.IsExpanded=$false
        $d.Request=$options
        $d.Stopping=$false
        $d.Guide=$false
        $d.Scan=$d.Verb -eq 'capacity scan'
        if ($d.Scan) { $options.Progress=[hashtable]::Synchronized(@{Cancel=$false;Count=0}) }
        $d.Job=[PowerShell]::Create()
        # No user input is ever evaluated. Materialize display strings off the dispatcher.
        $worker={
            param($Entry,$Request)
            $ErrorActionPreference='Stop'
            . $Entry
            $report=Invoke-Steward -Options $Request
            $allRows=@($report.Rows)
            foreach ($gap in (@($report.Gaps)+@($report.CoverageGaps))) {
                if ($gap) { $allRows+=[pscustomobject]@{ Name='Coverage · 覆盖范围';Status='Partial';Next=$gap } }
            }
            $items=@(foreach ($row in $allRows) {
                if ($null -eq $row) { continue }
                $title=$row.Name
                if (!$title) { $title=$row.Key }
                if (!$title) { $title=$row.Path }
                if (!$title) { $title=$row.Measure }
                if (!$title) { $title=$row.Component }
                if (!$title) { $title=$row.Kind }
                if (!$title) { $title=$row.Id }
                $next=$row.Next
                if (!$next) { $next=$row.Detail }
                if (!$next) { $next=$row.Reason }
                if ($row.Measure) { $next="$($row.Before) → $($row.After) B · Δ $($row.Delta)" }
                if ($row.Component) { $next="$($row.Bytes) B" }
                if (!$next) { $next=$row.Value }
                if (!$next) { $next=$row.Recommendation }
                if ($null -ne $row.LogicalBytes) { $next="$($row.Category) · $($row.LogicalBytes) B · $($row.Task)" }
                $status=$row.Status
                if (!$status) { $status=$report.Status }
                if (!$title -or !$next) {
                    $props=@($row.PSObject.Properties | Where-Object { $_.Name -ne 'Status' -and $null -ne $_.Value })
                    if (!$title -and $props.Count) { $title=$props[0].Value }
                    if (!$next -and $props.Count -gt 1) { $next=$props[1].Value }
                }
                [pscustomobject]@{
                    Name=[string]$title
                    Status=[string]$status
                    Next=[string]$next
                    Raw=$row
                }
            })
            [pscustomobject]@{Summary=$report.Summary;Items=$items}
        }
        [void]$d.Job.AddScript($worker.ToString()).AddArgument($d.Entry).AddArgument($options)
        $d.Handle=$d.Job.BeginInvoke()
        $d.Options.IsEnabled=$false
        $d.Run.IsEnabled=$false
        $d.Language.IsEnabled=$false
        $d.Info.IsEnabled=$false
        $d.Summary.Text=Get-StewardLabel 'Reading evidence…|正在读取证据…'
        $d.Activity.Visibility='Visible'
        $d.Activity.IsIndeterminate=$true
        if (!$d.StateWrite -and ($d.Scan -or !$options.OutputPath)) {
            $d.Cancel.Visibility='Visible'
            $d.Cancel.IsEnabled=$true
        }
        $d.Timer.Start()
    } catch {
        if ($d.Job) { $d.Job.Dispose(); $d.Job=$null }
        $d.Summary.Text=$_.Exception.Message
        $d.Run.Content=Get-StewardLabel 'Retry|重试'
    }
}

function Stop-StewardWork {
    $d=$script:Desk
    if (!$d.Job -or $d.Stopping -or $d.Cancel.Visibility -ne 'Visible') { return }
    $d.Stopping=$true
    $d.Cancel.IsEnabled=$false
    $d.Summary.Text=Get-StewardLabel 'Stopping…|正在取消…'
    if ($d.Scan) { $d.Request.Progress.Cancel=$true }
    else { [void]$d.Job.BeginStop($null,$null) }
}

function Complete-StewardWork {
    $d=$script:Desk
    if (!$d.Job) { return }
    if (!$d.Handle.IsCompleted) {
        if ($d.Scan -and !$d.Stopping) {
            $d.Summary.Text="$(Get-StewardLabel 'Entries visited|已访问条目')  $($d.Request.Progress.Count)"
        }
        return
    }
    $d.Timer.Stop()
    try {
        $result=$d.Job.EndInvoke($d.Handle)
        if ($d.Job.HadErrors) { throw $d.Job.Streams.Error[0] }
        if ($result.Count -ne 1) { throw (Get-StewardLabel 'Missing report|缺少报告') }
        Show-StewardResult $result[0]
        $d.Run.Content=if ($d.StateWrite) {Get-StewardLabel 'Review and save|核对并保存'}
            elseif ($d.Verb -in 'handoff export','handoff record') { Get-StewardLabel 'Create handoff|生成交接包' }
            else {Get-StewardLabel 'Check again|重新检查'}
    } catch {
        $d.Summary.Text=if ($d.Stopping -and !$d.Scan) {Get-StewardLabel 'Cancelled|已取消'} else {$_.Exception.Message}
        $d.Run.Content=Get-StewardLabel 'Retry|重试'
    } finally {
        $d.Job.Dispose()
        $d.Job=$null
        $d.Activity.Visibility='Collapsed'
        $d.Activity.IsIndeterminate=$false
        $d.Cancel.Visibility='Collapsed'
        $d.Options.IsEnabled=$true
        $d.Language.IsEnabled=$true
        $d.Info.IsEnabled=$true
        $d.Run.IsEnabled=$true
    }
}

function New-StewardWindow {
    param([bool]$Chinese=([Globalization.CultureInfo]::CurrentUICulture.TwoLetterISOLanguageName -eq 'zh'))
    $rootPath=Split-Path $PSScriptRoot -Parent
    $xml=[xml][IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Steward.xaml'))
    $view=[Windows.Markup.XamlReader]::Load([Xml.XmlNodeReader]::new($xml))
    $view.Width=[Math]::Min($view.Width,[Windows.SystemParameters]::WorkArea.Width)
    $view.Height=[Math]::Min($view.Height,[Windows.SystemParameters]::WorkArea.Height)
    $script:Desk=@{
        View=$view;Zh=$Chinese;Entry=(Join-Path $rootPath 'scripts/Steward.ps1')
        Timer=[Windows.Threading.DispatcherTimer]::new()
        Items=@();Updating=$true;Fields=@{};Request=@{}
    }
    $d=$script:Desk
    foreach ($element in $xml.SelectNodes('//*[@*[local-name()="Name"]]')) {
        $d[$element.Name]=$view.FindName($element.Name)
    }
    $d.Area.Add_SelectionChanged({ if (!$script:Desk.Updating) { Set-StewardSelection } })
    $d.Action.Add_SelectionChanged({ if (!$script:Desk.Updating) { Set-StewardForm } })
    $d.Run.Add_Click({ Start-StewardWork })
    $d.Cancel.Add_Click({ Stop-StewardWork })
    $d.Timer.Interval=[TimeSpan]::FromMilliseconds(150)
    $d.Timer.Add_Tick({ Complete-StewardWork })
    $d.Language.Add_Click({
        $items=$script:Desk.Items
        $summary=$script:Desk.Summary.Text
        $script:Desk.Zh=!$script:Desk.Zh
        Set-StewardLanguage
        if ($items.Count) {
            $script:Desk.Items=$items
            $script:Desk.Summary.Text=$summary
            Update-StewardRows
        }
    })
    $d.Info.Add_Click({
        if ($script:Desk.Guide -and $script:Desk.Drawer.IsExpanded) {
            $script:Desk.Guide=$false
            $script:Desk.Details.Clear()
            if ($script:Desk.Rows.SelectedItem) {
                $script:Desk.Details.Text=ConvertTo-Json -InputObject $script:Desk.Rows.SelectedItem.Raw -Depth 48
                $script:Desk.Details.ScrollToHome()
            } else { $script:Desk.Drawer.IsExpanded=$false }
            return
        }
        $script:Desk.Guide=$true
        $name=switch ($script:Desk.Area.SelectedIndex) {
            {$_ -in 0,1} {'inspect-storage.md'}
            {$_ -in 2,3} {'projects-tasks.md'}
            default {'stewardship.md'}
        }
        try {
            $docs=Join-Path (Split-Path (Split-Path $script:Desk.Entry -Parent) -Parent) 'docs'
            $path=Join-Path $docs $name
            foreach ($item in @($docs,$path)) {
                if ([IO.File]::GetAttributes($item) -band [IO.FileAttributes]::ReparsePoint) { throw 'Linked guide rejected.' }
            }
            $script:Desk.Details.Text=[IO.File]::ReadAllText($path)
        } catch { $script:Desk.Details.Text="docs/$name · $($_.Exception.Message)" }
        $script:Desk.Drawer.IsExpanded=$true
        $script:Desk.Details.ScrollToHome()
    })
    $d.Find.Add_TextChanged({Update-StewardRows})
    $d.Rows.Add_SelectionChanged({
        $script:Desk.Guide=$false
        $selected=$script:Desk.Rows.SelectedItem
        if ($null -ne $selected) {
            $script:Desk.Details.Text=ConvertTo-Json -InputObject $selected.Raw -Depth 48
            $script:Desk.Details.ScrollToHome()
        } else { $script:Desk.Details.Clear() }
    })
    $d.Rows.Add_MouseDoubleClick({ $script:Desk.Drawer.IsExpanded=$true })
    $d.Rows.Add_PreviewKeyDown({
        if ($_.Key -eq 'Enter') { $script:Desk.Drawer.IsExpanded=$true;[void]$script:Desk.Details.Focus();$_.Handled=$true }
    })
    $view.Add_SizeChanged({$script:Desk.Details.Height=[Math]::Max(66,$script:Desk.View.ActualHeight * .24)})
    $view.Add_Closing({
        if ($script:Desk.Job) {
            $_.Cancel=$true
            Stop-StewardWork
            $script:Desk.Summary.Text=Get-StewardLabel 'Wait for the result, then close.|请等待操作结束后关闭。'
        }
    })
    Set-StewardLanguage
    return $view
}
