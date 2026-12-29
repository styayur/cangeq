#requires -Version 5.1
param([switch]$Restore,[switch]$Capture,[switch]$NoShow,[string]$ProfilePath='')
$ErrorActionPreference='Stop'
if ($Restore -and !$ProfilePath) { $ProfilePath=$env:CANGEQ_PROFILE_PATH }
$previewOnly=$env:CANGEQ_PREVIEW_ONLY -eq '1'
if ($previewOnly -and (!$Restore -or !$ProfilePath)) { throw 'Preview requires one explicit profile.' }
Add-Type -AssemblyName PresentationFramework,PresentationCore,WindowsBase
$ui=$PSScriptRoot
$repo=Split-Path $ui -Parent
. (Join-Path $repo 'scripts/Architecture.ps1')
$markup=[IO.File]::ReadAllText("$ui\Architecture.xaml")
$win=[Windows.Markup.XamlReader]::Parse($markup)
$c=@{}
foreach ($match in [regex]::Matches($markup,'x:Name="(\w+)"')) {
    $control=$win.FindName($match.Groups[1].Value)
    if ($control) { $c[$match.Groups[1].Value]=$control }
}
$state=@{Profile=$null;Volumes=@();Pins=@{};History=[Collections.Stack]::new();Catalog=@(Get-CangeqCatalog)
    English=([Globalization.CultureInfo]::CurrentUICulture.TwoLetterISOLanguageName -ne 'zh');Mode='System'
    Page=0;Busy=$false;Updating=$false;View='Home';Item=$null;Install=$null;Hash='';Job='';Delta=@();Imported=''}
$texts=[Collections.ArrayList]::new()
function Register-CangeqStrings($parent) {
    foreach ($node in [Windows.LogicalTreeHelper]::GetChildren($parent)) {
        if ($node -isnot [Windows.FrameworkElement]) {continue}
        $prop=if ($node -is [Windows.Controls.TextBlock]){'Text'}elseif($node -is [Windows.Controls.Primitives.ButtonBase]){'Content'}
        if ($prop -and $node.$prop -is [string] -and $node.$prop.Contains('|')) {
            [void]$texts.Add(@($node,$prop,$node.$prop))
        }
        Register-CangeqStrings $node
    }
}
Register-CangeqStrings $win
function L([string]$Pair) {
    if ($state.English -and $Pair.Contains('|')) { return $Pair.Split('|')[1] }
    return $Pair.Split('|')[0]
}
function Set-Visible($Control,[bool]$Show) { $Control.Visibility=if ($Show){'Visible'}else{'Collapsed'} }
function Set-ArchitectureMaterial([bool]$Dark,[bool]$Contrast) {
    if ($NoShow -or $previewOnly -or $env:CANGEQ_ACCESS_BINDINGS) { return }
    try {
        $handle=[Windows.Interop.WindowInteropHelper]::new($win).Handle
        if ($handle -eq [IntPtr]::Zero) { return }
        if (!('Cangeq.WindowMaterial' -as [type])) {
            Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
namespace Cangeq {
 public static class WindowMaterial {
    [DllImport("dwmapi.dll")]
    private static extern int DwmSetWindowAttribute(IntPtr h,int attribute,ref int value,int bytes);
    public static bool Apply(IntPtr h,bool dark,bool contrast) {
        int theme=dark ? 1 : 0, background=contrast ? 1 : 2;
        DwmSetWindowAttribute(h,20,ref theme,4);
        return DwmSetWindowAttribute(h,38,ref background,4)==0 && !contrast;
    }
 }
}
"@
        }
        $source=[Windows.Interop.HwndSource]::FromHwnd($handle)
        if ([Cangeq.WindowMaterial]::Apply($handle,$Dark,$Contrast)) {
            $source.CompositionTarget.BackgroundColor=[Windows.Media.Colors]::Transparent
            $win.Background=[Windows.Media.Brushes]::Transparent
            $win.Resources['Base'].Opacity=0.62
        } else {
            $win.SetResourceReference([Windows.Controls.Control]::BackgroundProperty,'Base')
        }
    } catch { $win.SetResourceReference([Windows.Controls.Control]::BackgroundProperty,'Base') }
}
function Set-ArchitectureTheme {
    $hc=[Windows.SystemParameters]::HighContrast
    $dark=$state.Mode -eq 'Dark'
    if ($state.Mode -eq 'System') {
        $personal=[Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Software\Microsoft\Windows\CurrentVersion\Themes\Personalize')
        if ($personal) { $dark=$personal.GetValue('AppsUseLightTheme',1) -eq 0; $personal.Dispose() }
    }
    $colors=if ($hc -or $state.Mode -eq 'Contrast') {
        @([Windows.SystemColors]::WindowColor,[Windows.SystemColors]::WindowTextColor,[Windows.SystemColors]::WindowColor,
          [Windows.SystemColors]::WindowColor,[Windows.SystemColors]::WindowTextColor,[Windows.SystemColors]::HighlightColor,
          [Windows.SystemColors]::WindowTextColor,[Windows.SystemColors]::ControlColor,[Windows.SystemColors]::HighlightTextColor,[Windows.SystemColors]::WindowTextColor)
    } elseif ($dark) { '#18212D','#F2F6FF','#202B38','#2A3646','#49586C','#87CAFF','#BDCBDA','#21486C','#09192C','#FFDC91' }
    else { '#EAF2FA','#172331','#F7FAFD','#FFFFFF','#D6DFE8','#0067B8','#4F6072','#D9EBFC','#FFFFFF','#934506' }
    $index=0
    foreach ($name in 'Base','Ink','Panel','Card','Line','Accent','Muted','Highlight','OnAccent','Alert') {
        $win.Resources[$name]=[Windows.Media.SolidColorBrush]::new([Windows.Media.Color]$colors[$index++])
    }
    $c.Theme.ToolTip=$state.Mode
    Set-ArchitectureMaterial $dark ($hc -or $state.Mode -eq 'Contrast')
}
$pages='概览|Overview','目录规划|Folders','软件部署|Applications','开发环境|Development','工程管理|Projects','存储管理|Storage','重装交接|Handoff','设置|Settings'
$glyphs=0xE80F,0xE8B7,0xE71D,0xE756,0xE8D4,0xEDA2,0xE8B5,0xE713
function Set-ArchitectureNavigation([double]$Width=$win.ActualWidth) {
    $compact=$Width -gt 0 -and $Width -lt 1050
    $narrow=$Width -gt 0 -and $Width -lt 860
    $c.Rail.Width=if($compact){62}else{196}
    $c.Badge.Visibility=if($compact){'Collapsed'}else{'Visible'}
    $c.RightWidth.Width=if($narrow){0}else{334}
    $c.BottomHeight.Height=if($narrow){186}else{0}
    [Windows.Controls.Grid]::SetColumn($c.Properties,[int](!$narrow))
    [Windows.Controls.Grid]::SetRow($c.Properties,[int]$narrow)
    $c.Properties.Margin=if($narrow){'0,8,0,0'}else{'12,0,0,0'}
    $c.Navigation.Children.Clear()
    for ($i=0;$i -lt $pages.Count;$i++) {
        $button=[Windows.Controls.Button]::new()
        $label=L $pages[$i]
        $button.Tag=$i;$button.ToolTip=$label
        if ($previewOnly -and $i -in 0,4,6) { $button.IsEnabled=$false }
        $button.HorizontalContentAlignment='Left'
        $button.FontFamily='Segoe Fluent Icons, Segoe MDL2 Assets, Segoe UI, Microsoft YaHei UI'
        $button.Padding='11,11'
        $button.Content=if ($compact){[string][char]$glyphs[$i]}else{([string][char]$glyphs[$i])+'    '+$label}
        if (!$compact) {
            $wrap=[Windows.Controls.StackPanel]::new();$wrap.Orientation='Horizontal'
            $icon=[Windows.Controls.TextBlock]::new();$icon.Text=[char]$glyphs[$i];$icon.FontFamily='Segoe Fluent Icons, Segoe MDL2 Assets'
            $txt=[Windows.Controls.TextBlock]::new();$txt.Text=$label;$txt.FontFamily=$win.FontFamily;$txt.Margin='12,0,0,0'
            [void]$wrap.Children.Add($icon);[void]$wrap.Children.Add($txt);$button.Content=$wrap
        }
        $button.BorderBrush=[Windows.Media.Brushes]::Transparent
        $button.Background=if ($i -eq $state.Page){$win.Resources['Highlight']}else{[Windows.Media.Brushes]::Transparent}
        [Windows.Automation.AutomationProperties]::SetName($button,$label)
        $button.Add_Click({param($sender,$eventArgs) Invoke-ArchitectureAction { Show-ArchitecturePage ([int]$sender.Tag) } })
        [void]$c.Navigation.Children.Add($button)
    }
    $c.Title.Text=L $pages[$state.Page]
}
function Set-ArchitectureLanguage {
    foreach ($row in $texts) { $node=$row[0];$prop=$row[1];$node.$prop=L $row[2] }
    $c.Language.Content=if($state.English){'中文'}else{'English'}
    Set-ArchitectureNavigation
}
function Set-ArchitectureView([string]$View) {
    $state.View=$View
    Set-Visible $c.Home ($View -eq 'Home')
    Set-Visible $c.Device ($View -eq 'Edit')
    Set-Visible $c.Editor ($View -eq 'Edit')
    Set-Visible $c.Log ($View -notin 'Edit','Home')
    Set-Visible $c.Undo ($View -eq 'Edit')
    Set-Visible $c.Save ($View -eq 'Edit')
    Set-Visible $c.Back ($View -notin 'Edit','Home')
    Set-Visible $c.Preview ($View -eq 'Edit')
    Set-Visible $c.Create ($View -eq 'Folders' -and [bool]$state.Hash -and !$env:CANGEQ_ACCESS_BINDINGS)
    Set-Visible $c.Review ($View -in 'Folders','Created','Result' -and !$env:CANGEQ_ACCESS_BINDINGS)
    Set-Visible $c.Apply ($View -eq 'Software' -and [bool]$state.Install -and !$env:CANGEQ_ACCESS_BINDINGS)
    if ($previewOnly) {
        foreach ($key in 'Plan','Save','Capture','Recapture','Browse','Refresh','Preview','Create','Review','Apply','Classic','Handoff','Inspect','Volume','Configure','Strict') {
            $c[$key].IsEnabled=$false
            Set-Visible $c[$key] $false
        }
    }
    Set-Visible $c.Progress $state.Busy
    Set-Visible $c.Cancel ($state.Busy -and $state.Job -notin 'Apply','Create')
}
function Invoke-ArchitectureAction([scriptblock]$Action) {
    if ($state.Busy) {return}
    $state.Error=''
    try { & $Action } catch { $c.Status.Text=$_.Exception.Message; $state.Error=$_.ScriptStackTrace }
}
function Get-SelectedKeys {
    foreach ($tier in 'Now','Development','Later') { if ($c[$tier].IsChecked) {$state.Profile.$tier} }
}
function Get-RootMap {
    $map=@{}
    foreach ($line in $state.Profile.Roots) {
        $key,$name=$line.Split('=')
        $disk=if ($state.Pins.ContainsKey($key)) {$state.Pins[$key]}else{$c.Volume.SelectedItem}
        $map[$key]=if($disk){$disk.Drive+$name}else{"‹$key›\$name"}
    }
    $map
}
function Add-ArchitectureNode($parent,$text,$data) {
    $item=[Windows.Controls.TreeViewItem]::new()
    $item.Header=$text; $item.Tag=$data;$item.ToolTip=$data.Path
    [Windows.Automation.AutomationProperties]::SetName($item,$text)
    [void]$parent.Items.Add($item)
    $item
}
function Show-ArchitectureDetail($data) {
    if (!$data) {return}
    $state.Item=$data
    $c.ItemName.Text=$data.Name
    $c.FullPath.Text=$data.Path
    $c.Relative.Text=$data.Relative
    $c.Info.Text=$data.Detail
    $c.Impact.Text=$data.Impact
    $c.Relative.IsEnabled=$data.Editable
    $c.Change.IsEnabled=$data.Editable
    $c.Toggle.IsEnabled=$data.Kind -ne 'Derived'
    $c.Add.IsEnabled=$data.Kind -eq 'Root'
    Set-Visible $c.Pin ($data.Kind -eq 'Root')
    Set-Visible $c.Locate ($data.Kind -eq 'Package' -and $data.Key -in @(Get-SelectedKeys))
    $c.Locate.Content=if ($state.Page -in 1,5) { L '转到软件|Show application' } else { L '转到目录|Show folder' }
    $c.Pin.Items.Clear()
    [void]$c.Pin.Items.Add((L '跟随默认卷|Follow default drive'))
    $c.Pin.SelectedIndex=0
    foreach ($v in $state.Volumes) {
        [void]$c.Pin.Items.Add((L '固定到 |Pin to ')+$v.Drive)
        if ($state.Pins[$data.Key] -and $state.Pins[$data.Key].VolumeId -eq $v.VolumeId) {$c.Pin.SelectedIndex=$c.Pin.Items.Count-1}
    }
}
function Update-ArchitectureIntent {
    $state.Hash='';$state.Install=$null
    $keys=@(Get-SelectedKeys)
    $enabled=[bool]$c.Configure.IsChecked
    $node='fnm' -in $keys
    $python='uv' -in $keys
    Set-Visible $c.Versions ($enabled -and ($node -or $python))
    $c.NodeVersion.IsEnabled=$c.PnpmVersion.IsEnabled=$node -and !$previewOnly
    $c.PythonVersion.IsEnabled=$python -and !$previewOnly
    $hint=@()
    if (!$state.Profile.PSObject.Properties['Configure']) { $hint+=L '旧方案，请确认初始化选择。|Legacy profile. Review setup.' }
    if ($enabled) {
        if ($node) { $hint+=L 'fnm → Node（auto 复用或下载 LTS）+ npm。pnpm 填精确版本，留空跳过。|fnm → Node (auto reuses or downloads LTS) + npm. Exact pnpm version or leave blank to skip.' }
        if ($python) { $hint+=L 'uv → Python 3。|uv → Python 3.' }
        $hint+=L '按项目版本填写。可能下载并更新用户 PATH。|Match project pins. May download and update user PATH.'
    } elseif ($node -or $python) {
        $hint+=L '仅安装工具及存储保护。需要 Node、npm、pnpm 或 Python 时请勾选初始化。|Tools and storage guards only. Select runtime setup for Node, npm, pnpm or Python.'
    }
    $c.RuntimeHint.Text=$hint -join ' '
}
function Update-ArchitectureTree([string]$FocusKey='') {
    if (!$state.Profile) {return}
    $state.Install=$null;$state.Hash='';$state.Updating=$true
    $c.Tree.Items.Clear()
    $profile=$state.Profile
    $selected=@(Get-SelectedKeys)
    Update-ArchitectureIntent
    $roots=Get-RootMap
    $parents=@{};$nodes=@{};$override=@{};$versions=@{}
    foreach ($kv in $profile.Locations){$k,$v=$kv.Split('=');$override[$k]=$v}
    foreach ($kv in $profile.Versions){$k,$v=$kv.Split('=');$versions[$k]=$v}
    $filter=$c.Search.Text.Trim()
    $c.Now.Content=(L '马上能用|Daily essentials')+" ($($profile.Now.Count))"
    $c.Development.Content=(L '开发就绪|Development')+" ($($profile.Development.Count))"
    $c.Later.Content=(L '按需补齐|Optional')+" ($($profile.Later.Count))"
    $volume=$c.Volume.SelectedItem
    $c.Disk.Text=if($volume){"$($volume.Drive) · NTFS · $($volume.VolumeId.Substring(0,10)) · $($volume.FreeGB) GiB "+(L '可用|available')}else{L '尚未绑定 · 可离线查看|No drive bound · offline preview'}
    $c.Space.Text=(L '已选软件|Selected apps')+" $($selected.Count)  ·  "+(L '目录|Folders')+" $($profile.Folders.Count)  ·  "+(L '安装峰值未知，请预留空间|Peak space unknown')
    $c.Undo.IsEnabled=$state.History.Count -gt 0
    if ($state.Page -in 1,5) {
        foreach ($line in $profile.Roots) {
            $id,$name=$line.Split('=')
            $pin=if($state.Pins[$id]){'  ●'}else{''}
            $count=@($profile.Folders | Where-Object {$_.StartsWith($id+'\')}).Count
            $affected=@(if ($id -eq 'Apps') { $state.Catalog|Where-Object { $_.Key -in $selected -and $_.Deployment.LocationRole -ne 'Native' }|ForEach-Object Key })
            $marker=if ($id -in $profile.Folders) {'▰'} else {'○'}
            $data=@{Kind='Root';Key=$id;Name=$name;Relative=$name;Path=$roots[$id];Editable=$true;Detail=" $id  ·  "+(L '一级目录|Root folder');Impact="$count "+(L '个子目录随父目录联动。更新后请核对所有变动路径。|folders follow this root. Check all affected paths.')}
            if ($affected.Count) { $data.Impact+=' '+($affected -join ', ') }
            $parents[$id]=Add-ArchitectureNode $c.Tree ("$marker   $name$pin    ·    "+$roots[$id]) $data
            $nodes[$id]=$parents[$id]
            foreach ($child in $profile.Folders) {
                if (!$child.StartsWith($id+'\')) {continue}
                $rel=$child.Substring($id.Length+1)
                if ($filter -and $child.IndexOf($filter,[StringComparison]::OrdinalIgnoreCase) -lt 0) {continue}
                $row=@{Kind='Child';Parent=$id;Key=$child;Name=$rel;Relative=$rel;Path=$roots[$id]+'\'+$rel;Editable=$true;Detail=(L '仅创建缺少的目录|Create only if missing');Impact=(L '移出方案不会删除内容。|Removing a row preserves existing files.')}
                $nodes[$child]=Add-ArchitectureNode $parents[$id] ("▫   $rel") $row
            }
        }
    }
    foreach ($app in $state.Catalog) {
        $id=$app.Key
        $checked=$id -in $selected
        if ($state.Page -in 1,5 -and !$checked) {continue}
        $role=$app.Deployment.LocationRole
        $editable=$role -eq 'Apps'
        $rel=if($override[$id]){$override[$id]}else{$app.Deployment.Subdirectory}
        $label=if($id -in 'OpenJDK21','SysinternalsSuite'){L '受管副本|Managed copy'}elseif($override[$id]){L '单项请求|Override'}elseif($editable){L '继承请求|Inherited request'}elseif($id -eq 'Rustup'){L '工具管理|Managed'}else{L '厂商决定|Vendor'}
        $dest=if($editable){$roots.Apps+'\'+$rel}elseif($id -eq 'Rustup'){$roots.Apps+'\tools\cargo'}else{L '可能写入系统盘|May use the system drive'}
        $detail="$($app.Source):$($app.Id)  ·  $label  ·  $($app.Privilege)"
        if ($versions[$id]) { $detail+=" · "+(L '旧版|Previous')+" $($versions[$id]) → $($app.VersionPolicy)" }
        $mark=if ($checked){'✓'}else{'○'}
        if ($filter -and "$id $($app.Name) $detail $dest $mark $($app.Category)".IndexOf($filter,[StringComparison]::OrdinalIgnoreCase) -lt 0) {continue}
        $row=@{Kind='Package';Key=$id;Name=$app.Name;Relative=$rel;Path=$dest;Editable=($editable -and $checked);Detail=$detail;Impact=(L '安装器可能忽略路径。已装软件按新机证据原位复用。旧版本仅供比对。|Installers can ignore requests. Reuse requires fresh evidence. Previous versions are hints.')}
        $parent=if ($parents.Apps -and $role -ne 'Native'){$parents.Apps}else{$c.Tree}
        $nodes[$id]=Add-ArchitectureNode $parent "$mark   $($app.Name)   ·   $label" $row
    }
    if ($parents.Apps -and !$filter) {
        foreach ($kv in @(@('Data','whinset','State'),@('Cache','whinset\artifacts','Artifacts'),@('Apps','whinset','CLI'),@('Temp','whinset','Temp'),@('Apps','runtimes\Python','uv'),@('Cache','uv','uv'))) {
            $key,$rel,$source=$kv
            if ($source -eq 'uv' -and 'uv' -notin $selected) {continue}
            $detail=L '部署时按需创建，目录初始化不会配置环境。|Derived at deployment. Folder creation leaves settings untouched.'
            $null=Add-ArchitectureNode $parents[$key] "↳  $rel  ·  $source" @{Kind='Derived';Key=$rel;Name=$source;Path=$roots[$key]+'\'+$rel;Detail=$detail;Editable=$false}
        }
    }
    if ($filter) {
        foreach ($id in $parents.Keys) {
            $entry=$parents[$id]
            if ($entry.Items.Count) { $entry.IsExpanded=$true }
            elseif ($entry.Header.IndexOf($filter,[StringComparison]::OrdinalIgnoreCase) -lt 0) {
                $c.Tree.Items.Remove($entry)
                $nodes.Remove($id)
            }
        }
    }
    $state.Updating=$false
    $first=if($FocusKey -and $nodes[$FocusKey]){$nodes[$FocusKey]}elseif($c.Tree.Items.Count){$c.Tree.Items[0]}
    if ($first) {$first.IsSelected=$true;Show-ArchitectureDetail $first.Tag; $first.BringIntoView()}
    $c.Properties.IsEnabled=[bool]$first
    if (!$first) {
        $state.Item=$null
        foreach ($id in 'ItemName','Info','Relative','FullPath','Impact') { $c[$id].Text='' }
        $c.ItemName.Text=L '未找到匹配项|No matches'
    }
}

function Set-ArchitectureProfile($profile) {
    Test-CangeqProfile $profile
    foreach ($tier in 'Now','Development','Later') {
        $c[$tier].IsChecked=if ($profile.PSObject.Properties['Groups']) { $tier -cin $profile.Groups } else { $tier -ne 'Later' }
    }
    $prefs=Get-CangeqPreferences $profile
    $c.Configure.IsChecked=$prefs.Configure
    $c.Strict.IsChecked=$prefs.StrictLocation
    foreach ($id in 'NodeVersion','PnpmVersion','PythonVersion') { $c[$id].Text=$prefs[$id] }
    $state.Profile=$profile;$state.Pins=@{};$state.History.Clear();$c.Volume.SelectedIndex=-1;$state.Volumes=@();$c.Volume.ItemsSource=$null
    $c.Search.Clear()
    $state.Page=1
    Set-ArchitectureNavigation
    Set-ArchitectureView Edit
    Update-ArchitectureTree
    $digest=(New-CangeqEnvelope $profile).Sha256
    $note=L '请另存摘要，核对后选择目标卷。人工项|Keep this digest separately. Review the drive and manual steps'
    $c.Status.Text="$note · $($profile.Manual -join ', ') · SHA-256 $digest"
}
function Get-ArchitectureExport {
    $copy=ConvertFrom-StewardJson (ConvertTo-Json $state.Profile -Depth 8 -Compress)
    $active=@(foreach ($tier in 'Now','Development','Later') { if ($c[$tier].IsChecked) { $tier } })
    foreach ($id in 'Groups','Configure','StrictLocation','NodeVersion','PnpmVersion','PythonVersion') { $copy.PSObject.Properties.Remove($id) }
    $copy|Add-Member NoteProperty Groups $active
    $copy|Add-Member NoteProperty Configure ([bool]$c.Configure.IsChecked)
    $copy|Add-Member NoteProperty StrictLocation ([bool]$c.Strict.IsChecked)
    foreach ($id in 'NodeVersion','PnpmVersion','PythonVersion') { $copy|Add-Member NoteProperty $id $c[$id].Text.Trim() }
    $copy.Created=[datetimeoffset]::UtcNow.ToUnixTimeSeconds()
    New-CangeqEnvelope $copy
}
function New-ArchitectureDraft {
    $p=New-CangeqProfile $null
    $p.Now=@('Notepad3','PowerShell7','Git','SevenZip')
    $p.Development=@('GitHubCLI','fnm','uv')
    Set-ArchitectureProfile $p
}
function Show-ArchitecturePage([int]$Page) {
    if ($Page -eq 0) { $state.Page=0; Set-ArchitectureNavigation;Set-ArchitectureView Home; $c.Status.Text=''; return }
    if ($Page -in 4,6) { Start-ArchitectureClassic -Steward; return }
    if ($Page -eq 7) { $state.Page=7;Set-ArchitectureNavigation;Set-ArchitectureView Settings
        $c.Log.Text=(L '使用右上角切换语言与主题。高级部署提供原有设置、日志和重试功能。|Use the title bar for language, theme and advanced settings, logs and retry.')+[Environment]::NewLine+
        (L '新机可选初始化开发环境。审阅时列出存储变量和操作，不复制旧 PATH 或账户。|Review environment changes before applying. Old PATH and accounts are never imported.')
        return
    }
    if (!$state.Profile){New-ArchitectureDraft}
    $state.Page=$Page; Set-ArchitectureNavigation;Set-ArchitectureView Edit
    $c.Search.Text=if ($Page -eq 3){'Developer'}else{''}
    Update-ArchitectureTree
}
function Start-ArchitectureClassic([switch]$Steward) {
    if ($previewOnly -or $env:CANGEQ_ACCESS_BINDINGS) {throw 'Restricted inspection session.'}
    $arg='-NoProfile -STA -ExecutionPolicy RemoteSigned -File "'+$ui+'\Whinset.Gui.ps1"'
    if($Steward){$arg+=' -Steward'}
    Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -ArgumentList $arg -WorkingDirectory $repo -WindowStyle Hidden
}
function Edit-ArchitectureDraft($Action,$Template) {
    $item=$state.Item
    $backup=@{Profile=ConvertTo-Json $state.Profile -Depth 8 -Compress;Pins=$state.Pins.Clone()}
    $p=ConvertFrom-StewardJson $backup.Profile
    $pins=$backup.Pins.Clone()
    $text=$c.Relative.Text
    $id=$item.Key
    if ($Action -eq 'Template') { $p.Folders=@($p.Folders+(Get-CangeqTemplates)[$Template]|Sort-Object -Unique) }
    elseif ($Action -eq 'Toggle') {
        if ($item.Kind -eq 'Package') {
            if ($id -in @(Get-SelectedKeys)) {
                foreach ($tier in 'Now','Development','Later') { $p.$tier=@($p.$tier|Where-Object {$_ -ne $id}) }
                $p.Locations=@($p.Locations|Where-Object {$_.Split('=')[0] -ne $id})
            } else {
                foreach ($tier in 'Now','Development','Later') { $p.$tier=@($p.$tier|Where-Object {$_ -ne $id}) }
                $p.Now+=@($id);$c.Now.IsChecked=$true
            }
        } elseif ($id -in $p.Folders) {
            $p.Folders=@($p.Folders|Where-Object {$_ -ne $id -and !$_.StartsWith($id+'\')})
        } else { $p.Folders+=@($id) }
    } else {
        Assert-CangeqRelative $text
        if ($Action -eq 'Add') {
            if ($text -eq $item.Relative) {throw (L '先将右侧输入框改为子目录名。|Type a child name in Relative path.')}
            $p.Folders+=@("$id\$text")
        } elseif ($item.Kind -eq 'Root') {
            $p.Roots=@($p.Roots|ForEach-Object {if($_.Split('=')[0] -eq $id){"$id=$text"}else{$_}})
            if ($c.Pin.SelectedIndex -gt 0) {$pins[$id]=$state.Volumes[$c.Pin.SelectedIndex-1]}else{$pins.Remove($id)}
        } elseif ($item.Kind -eq 'Package') {
            $p.Locations=@($p.Locations|Where-Object {$_.Split('=')[0] -ne $id})+@("$id=$text")
        } else {
            $p.Folders=@($p.Folders|ForEach-Object {if($_ -eq $id -or $_.StartsWith($id+'\')){$item.Parent+'\'+$text+$_.Substring($id.Length)}else{$_}})
        }
    }
    Test-CangeqProfile $p
    $state.History.Push($backup)
    $state.Profile=$p;$state.Pins=$pins
    Update-ArchitectureTree $id
    $c.Status.Text=L '已更新草稿，磁盘未变更。|Draft updated. No disk changes.'
}
function Set-ArchitectureBusy([bool]$busy) {
    $state.Busy=$busy
    foreach ($area in 'Editor','Device','Navigation','Home','Save','Undo','Apply','Preview','Create','Review','Back','Classic','Language') { $c[$area].IsEnabled=!$busy }
    Set-Visible $c.Progress $busy
    Set-Visible $c.Cancel ($busy -and $state.Job -notin 'Apply','Create')
}
function Start-ArchitectureJob([string]$Job) {
    if ($state.Busy) {return}
    if ($previewOnly) { throw 'Offline profile preview only.' }
    if ($Job -in 'Folders','Create','Software' -and !$c.Volume.SelectedItem) {throw (L '先刷新卷并核对目标盘。|Detect and select a volume first.')}
    $state.Error=''
    $state.Events=[Collections.Concurrent.ConcurrentQueue[string]]::new()
    $request=@{Job=$Job;Progress=$state.Events;Hash='';Profile=$state.Profile;Volume=$c.Volume.SelectedItem;Pins=$state.Pins
        Selected=@(Get-SelectedKeys);Configure=[bool]$c.Configure.IsChecked;Strict=[bool]$c.Strict.IsChecked;Confirmed=$false}
    if ($Job -in 'Folders','Create','Software','Apply') {
        $request.Profile=ConvertFrom-StewardJson (Get-ArchitectureExport).Payload
    }
    if ($Job -eq 'Create') {
        if (!$state.Hash -or $state.View -ne 'Folders') { throw 'Review folders again.' }
        $request.Job='Folders';$request.Hash=$state.Hash
    }
    if ($Job -eq 'Apply') {
        if (!$state.Install -or $state.View -ne 'Software') { throw 'Review software again.' }
        $request.Confirmed=$true;$request.DirectoryHash=$state.Install.DirectoryHash;$request.Hash=$state.Install.Hash
        $state.Install=$null
    }
    $state.Job=$Job
    $state.Worker=[PowerShell]::Create()
    [void]$state.Worker.AddCommand("$ui\Architecture.Worker.ps1").AddArgument($request)
    $state.Handle=$state.Worker.BeginInvoke()
    Set-ArchitectureBusy $true
    $c.Status.Text=(L '正在处理，请稍候|Working')+"  ·  $Job"
    $timer.Start()
}
function Complete-ArchitectureJob {
    $line=''
    while ($state.Events.TryDequeue([ref]$line)) {
        $c.Log.AppendText([Environment]::NewLine+$line)
        $c.Log.ScrollToEnd()
    }
    if (!$state.Handle.IsCompleted) {return}
    $timer.Stop()
    try {
        $result=@($state.Worker.EndInvoke($state.Handle))
        if ($state.Worker.HadErrors) { throw $state.Worker.Streams.Error[0] }
        $r=$result[0]
        $nl=[Environment]::NewLine
        switch($state.Job){
            Capture {
                $p=New-CangeqProfile $r
                if ($state.Previous) {
                    $update=Update-CangeqProfile $state.Previous $r
                    $p=$update.Profile;$state.Delta=$update.Changes;$state.Previous=$null
                }
                Set-ArchitectureProfile $p
                $coverage=@(foreach ($gap in $r.Gaps) {"$($gap.Name) × $($gap.Count)"})
                $c.Status.Text=($coverage -join ' · ')+' '+(L '仅采集元数据。审阅后导出到新文件。|Metadata only. Review and export to a new file.')+" $($r.Software.Count) · "+($state.Delta -join ' / ')+" · "+$c.Status.Text
            }
            Volumes {
                $state.Volumes=$result
                $c.Volume.ItemsSource=$result
                $c.Volume.DisplayMemberPath='Drive'
                $c.Volume.SelectedIndex=if($result.Count -eq 1){0}else{-1}
                Update-ArchitectureTree
                $c.Status.Text=if($result.Count){L '请核实工作卷身份。不会按旧盘符自动关联。|Confirm volume identity. No old drive letters are reused.'}else{L '没有核实的非系统 NTFS 固定卷，可继续离线浏览。|No verified fixed non-system NTFS volume. Offline review is still available.'}
            }
            {$_ -in 'Folders','Create'} {
                $state.Hash=if (!$r.Blocked -and $state.Job -eq 'Folders'){$r.Hash}else{''}
                $lines=@(foreach ($v in $r.Capacity) { "$($v.Drive) $($v.FreeGB) GiB  ·  $($v.VolumeId)" })
                $lines+=@(foreach($i in $r.Items){"$($i.Status)   $($i.Path)   ·   $($i.Role)"})
                $lines+=@(foreach ($app in $r.Apps) {"$($app.Key)  ·  $($app.Mode)   $($app.Desired)  ·  $($app.Source) / $($app.Id)"})
                $lines+=@(L '软件位置仅供预览。下载、解压、缓存和峰值空间未知，目录创建不安装软件。|Application locations are estimates. Download, unpack, cache and peak sizes unknown. Folders only at this step.')
                $c.Log.Text=$lines -join $nl
                Set-ArchitectureView $(if($state.Job -eq 'Folders'){'Folders'}else{'Created'})
                $c.Review.IsEnabled=!$r.Blocked -and !@($r.Items|Where-Object Status -eq Create).Count
                $c.Status.Text=if($r.Blocked){L '目录冲突或卷身份变化。保留已完成项目，重新审阅。|Conflict or changed volume. Review again.'}else{L '仅创建目录无需联网。核对软件将调用 WinGet，可能联网刷新来源。|Folder creation works offline. Software review may refresh WinGet sources.'}
            }
            Software {
                $blocked=$r.Blockers.Count -or @($r.Items|Where-Object Paused).Count -or @($r.Items|Where-Object Mode -eq Conflict).Count
                $state.Install=if(!$blocked){$r}
                $lines=@(L '请核对来源、权限、协议和配置。只在已确认的新机继续。|Review sources, privileges, terms and settings. Continue on a confirmed new PC only.')
                $lines+=@(L '工具安装、运行环境配置、普通终端验证分别计证。安装后新开普通 PowerShell 7，运行 scripts\Test-DeveloperTerminal.ps1。|Check installation, runtime setup and terminal separately. Run scripts\Test-DeveloperTerminal.ps1 in a fresh standard PowerShell 7.')
                $lines+=@($r.Blockers)+@($r.Warnings)
                $lines+=@("SHA-256   $($r.Hash)")
                $lines+=@(foreach ($i in $r.Items) {"$($i.Key)  ·  $($i.Privilege)  ·  $($i.Mode)  ·  $($i.Action)  $($i.Desired)    $($i.Evidence) $($i.Observed)  $($i.PauseReason)"})
                $lines+=@(foreach ($i in $r.Steps) {"$($i.Id)  ·  $($i.Action)  ·  $($i.Privilege)  $($i.Description)"})
                $lines+=@(foreach ($v in $r.Variables) {"$($v.Status)   $($v.Key)   →   $($v.Desired)"})
                $c.Log.Text=$lines -join $nl
                Set-ArchitectureView Software
                $c.Status.Text=if($blocked){L '存在阻断项或严格位置要求。请移除未核实项目后重试。|Blocked or paused by location policy. Deselect unresolved items to retry.'}else{L '继续即接受软件和来源协议，配置所列变量、受管路径与设置。安装器可能请求同账户 UAC、写系统盘或要求重启。|Continue to accept package and source agreements and apply listed settings. Installers may request same-account UAC, system writes or a restart.'}
            }
            Apply {
                $lines=@("$($r.Status)  ·  $($r.ExitCode)  $($r.Error)","$($r.RunId)   $($r.LogPath)")
                $lines+=@(L '工具安装见 package。环境配置见 config。普通终端未核验，请在新开的普通 PowerShell 7 运行 scripts\Test-DeveloperTerminal.ps1。|Tools: package. Runtime setup: config. Terminal unverified. Open a fresh standard PowerShell 7 and run scripts\Test-DeveloperTerminal.ps1.')
                $lines+=@(foreach ($item in $r.Contract.Items) {
                    "$($item.Id)  ·  $($item.State)  ·  $($item.FailureReason)"
                    if ($item.Kind -eq 'package') {
                        $detail=@($r.State.Operations|Where-Object Id -eq $item.Id)[0]
                        $readback=$detail.RecoveryData
                        $path=if ($readback.ActualPath){$readback.ActualPath}elseif($readback.JavaHome){$readback.JavaHome}elseif($readback.InstallPath){$readback.InstallPath}else{L '位置未验证|Location unknown'}
                        (L '目标|Desired')+"  $($item.Location)   "+(L '回读|Observed')+"  $path  ·  $($readback.Discovery.Origin) $($readback.DirectoryCompliance)"
                    }
                })
                $c.Log.Text=$lines -join $nl
                Set-ArchitectureView Result
                $c.Status.Text=L '重新核对可只补缺失项。若需重启请本人先重启。用新普通终端验证工作流。|Review again to retry missing items. Restart manually if required. Test workflows in a new standard terminal.'
            }
        }
    } catch { $state.Error=$_.ScriptStackTrace;$c.Status.Text=$_.Exception.Message; $state.Install=$null;Set-Visible $c.Apply $false }
    finally {
        $state.Worker.Dispose();$state.Worker=$null;Set-ArchitectureBusy $false
        if ($state.View -in 'Folders','Created' -and ($r.Blocked -or @($r.Items|Where-Object Status -eq Create).Count)) { $c.Review.IsEnabled=$false }
    }
}


$timer=[Windows.Threading.DispatcherTimer]::new()
$timer.Interval=[timespan]::FromMilliseconds(140)
$timer.Add_Tick({Complete-ArchitectureJob})
$win.Add_Closing({param($sender,$eventArgs)
    if ($state.Busy -and $state.Job -in 'Apply','Create') {$eventArgs.Cancel=$true;return}
    $timer.Stop()
    if ($state.Worker){$state.Worker.Stop();$state.Worker.Dispose()}
})
$win.Add_SourceInitialized({Set-ArchitectureTheme})
$win.Add_SizeChanged({Set-ArchitectureNavigation})
$c.Language.Add_Click({$state.English=!$state.English;Set-ArchitectureLanguage;if ($state.View -eq 'Edit'){Update-ArchitectureTree $state.Item.Key}})
$c.Theme.Add_Click({$state.Mode=switch ($state.Mode) { System {'Dark'} Dark {'Light'} Light {'Contrast'} default {'System'} }; Set-ArchitectureTheme;Set-ArchitectureNavigation})
$c.Browse.Add_Click({Invoke-ArchitectureAction {
    if ($previewOnly -or $env:CANGEQ_ACCESS_BINDINGS){throw (L '受限模式请填入允许路径。|Enter a permitted path in restricted mode.')}
    $dlg=[Microsoft.Win32.OpenFileDialog]::new()
    $dlg.Filter='cangeq (*.json)|*.json';$dlg.DereferenceLinks=$false
    if ($dlg.ShowDialog($win)) {$c.FilePath.Text=$dlg.FileName;$c.Restore.Focus()|Out-Null}
}})
$c.Restore.Add_Click({Invoke-ArchitectureAction {
    if ($previewOnly -and $c.FilePath.Text -cne $ProfilePath) { throw 'Preview path changed.' }
    $p=Read-CangeqProfile $c.FilePath.Text $env:CANGEQ_PROFILE_DIGEST
    $state.Imported=$c.FilePath.Text
    Set-ArchitectureProfile $p
}})
$c.Save.Add_Click({Invoke-ArchitectureAction {
    if ($previewOnly -or $env:CANGEQ_ACCESS_BINDINGS) {throw 'Use the scoped CLI exporter in restricted mode.'}
    $dlg=[Microsoft.Win32.SaveFileDialog]::new();$dlg.Filter='cangeq (*.json)|*.json'
    $dlg.FileName='Workstation-'+[datetime]::Now.ToString('yyyyMMdd-HHmmss')+'.json'
    if ($dlg.ShowDialog($win)) {
        $doc=Get-ArchitectureExport
        Write-StewardJson $dlg.FileName $doc
        $c.Status.Text=$dlg.FileName+'  ·  SHA-256 '+$doc.Sha256
    }
}})
$c.Plan.Add_Click({Invoke-ArchitectureAction { New-ArchitectureDraft }})
$c.Inspect.Add_Click({Invoke-ArchitectureAction {Start-ArchitectureClassic -Steward}})
$c.Handoff.Add_Click({Invoke-ArchitectureAction {Start-ArchitectureClassic -Steward}})
$c.Classic.Add_Click({Invoke-ArchitectureAction {Start-ArchitectureClassic}})
$c.Capture.Add_Click({Invoke-ArchitectureAction {$state.Previous=$null;$state.Delta=@();Start-ArchitectureJob Capture}})
$c.Recapture.Add_Click({Invoke-ArchitectureAction {$state.Previous=Read-CangeqProfile $c.FilePath.Text;Start-ArchitectureJob Capture}})
$c.Refresh.Add_Click({Invoke-ArchitectureAction { Start-ArchitectureJob Volumes }})
$c.Back.Add_Click({Invoke-ArchitectureAction {if($state.Profile){Show-ArchitecturePage 1}else{Show-ArchitecturePage 0}}})
$c.Preview.Add_Click({Invoke-ArchitectureAction { Start-ArchitectureJob Folders }})
$c.Create.Add_Click({Invoke-ArchitectureAction { Start-ArchitectureJob Create }})
$c.Review.Add_Click({Invoke-ArchitectureAction { Start-ArchitectureJob Software }})
$c.Apply.Add_Click({Invoke-ArchitectureAction { Start-ArchitectureJob Apply }})
$c.Cancel.Add_Click({if($state.Worker -and $state.Job -notin 'Apply','Create'){ [void]$state.Worker.BeginStop($null,$null) }})
$c.Locate.Add_Click({Invoke-ArchitectureAction {
    $key=$state.Item.Key
    $page=if ($state.Page -in 1,5) {2} else {1}
    Show-ArchitecturePage $page
    Update-ArchitectureTree $key
}})
$c.Tree.Add_SelectedItemChanged({ if(!$state.Updating){ Show-ArchitectureDetail $c.Tree.SelectedItem.Tag }})
$c.Search.Add_TextChanged({Invoke-ArchitectureAction { Update-ArchitectureTree }})
$c.Volume.Add_SelectionChanged({ Invoke-ArchitectureAction {Update-ArchitectureTree $state.Item.Key} })
$c.Expand.Add_Click({foreach($item in $c.Tree.Items){$item.IsExpanded=!$item.IsExpanded}})
foreach ($id in 'Now','Development','Later','Configure','Strict') { $c[$id].Add_Click({Invoke-ArchitectureAction { Update-ArchitectureTree $state.Item.Key }}) }
foreach ($id in 'NodeVersion','PnpmVersion','PythonVersion') {
    $c[$id].Add_TextChanged({ if ($state.Profile) { Update-ArchitectureIntent } })
}
foreach ($id in 'Change','Add','Toggle') { $c[$id].Add_Click({param($sender,$eventArgs) Invoke-ArchitectureAction { Edit-ArchitectureDraft $sender.Name }}) }
$c.Undo.Add_Click({Invoke-ArchitectureAction {
    if ($state.History.Count) {
        $prev=$state.History.Pop();$state.Profile=ConvertFrom-StewardJson $prev.Profile;$state.Pins=$prev.Pins
        Update-ArchitectureTree $state.Item.Key
    }
}})
$c.Relative.Add_KeyDown({param($sender,$eventArgs)
    if($eventArgs.Key -eq 'Return') { Invoke-ArchitectureAction { Edit-ArchitectureDraft Change } }
    if($eventArgs.Key -eq 'Escape') { Show-ArchitectureDetail $state.Item }
})
foreach ($name in (Get-CangeqTemplates).Keys) {
    $b=[Windows.Controls.Button]::new();$b.Content=$name;$b.FontSize=12;$b.Padding='8,5'
    $b.Add_Click({param($sender,$eventArgs) Invoke-ArchitectureAction {Edit-ArchitectureDraft Template $sender.Content}})
    [void]$c.Templates.Children.Add($b)
}
Set-ArchitectureTheme
Set-ArchitectureLanguage
Set-ArchitectureView Home
if ($ProfilePath) {$c.FilePath.Text=$ProfilePath}
if ($Restore) {$c.Status.Text=L '选择私有方案并核对独立保存的摘要。|Choose the profile and compare your separately kept digest.'}
if ($Capture) { $c.Status.Text=L '点击采集并审阅。只读取登记信息和工具元数据。|Choose Capture and review to read registration and tool metadata.' }
if ($env:CANGEQ_ACCESS_BINDINGS) { $c.Classic.IsEnabled=$false; $c.Inspect.IsEnabled=$false; $c.Handoff.IsEnabled=$false }
if ($previewOnly) {
    $c.FilePath.IsReadOnly=$true
    Set-ArchitectureProfile (Read-CangeqProfile $ProfilePath $env:CANGEQ_PROFILE_DIGEST)
    $c.Status.Text=(L '仅离线预览，不探测卷，不写入。|Offline only. No drive scan or changes.')+' '+$c.Status.Text
}
if (!$NoShow) {[void]$win.ShowDialog()}
