#requires -Version 5.1
param([string]$Screenshots)
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$count=0
function Assert-View($condition,[string]$message) {
    if (!$condition) { throw $message }
    $script:count++
}
function Save-Render($view,[int]$width,[int]$height,[int]$scale,[string]$name) {
    $size=[Windows.Size]::new($width,$height)
    $view.Width=$width
    $view.Height=$height
    $view.Content.Measure($size)
    $view.Content.Arrange([Windows.Rect]::new($size))
    $view.Content.UpdateLayout()
    $view.Dispatcher.Invoke([Action]{},[Windows.Threading.DispatcherPriority]::ApplicationIdle)
    $view.Content.UpdateLayout()
    Assert-View ($script:Desk.Rows.ActualHeight -ge 60) "No space for rows in $name"
    Assert-View ($script:Desk.Run.ActualWidth -gt 0) "No space for controls in $name"
    $image=[Windows.Media.Imaging.RenderTargetBitmap]::new($width*$scale,$height*$scale,96*$scale,96*$scale,[Windows.Media.PixelFormats]::Pbgra32)
    $image.Render($view.Content)
    $writer=[Windows.Media.Imaging.PngBitmapEncoder]::new()
    $writer.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($image))
    $memory=[IO.MemoryStream]::new()
    try {
        $writer.Save($memory)
        Assert-View ($memory.Length -gt 8000) "Empty render $name"
        if ($Screenshots) {
            $file=[IO.File]::Open((Join-Path $Screenshots "$name.png"),'CreateNew','Write')
            try { $memory.WriteTo($file) } finally { $file.Dispose() }
        }
    } finally { $memory.Dispose() }
}
function Invoke-Control($button) {
    $button.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
}
function Wait-Desk {
    $watch=[Diagnostics.Stopwatch]::StartNew()
    while ($script:Desk.Job -and $watch.Elapsed.TotalSeconds -lt 30) {
        Start-Sleep -Milliseconds 25
        Complete-StewardWork
    }
    Assert-View (!$script:Desk.Job -and $script:Desk.Run.IsEnabled) 'Worker did not release controls'
}
if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT -or [Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') {
    throw 'Stewardship GUI tests require Windows and STA.'
}
Add-Type -AssemblyName WindowsBase, PresentationFramework, PresentationCore
. (Join-Path $root 'ui/Whinset.Gui.Steward.ps1')
$window=New-StewardWindow -Chinese $true
$d=$script:Desk
Assert-View ($d.Area.Items.Count -eq 6) 'Missing workspace area'
Assert-View ($d.Verb -eq 'inspect all' -and !$d.Job) 'No automatic observation'
$verbs=@()
for ($i=0; $i -lt $d.Area.Items.Count; $i++) {
    $d.Area.SelectedIndex=$i
    for ($j=0; $j -lt $d.Action.Items.Count; $j++) {
        $d.Action.SelectedIndex=$j
        $verbs+=$d.Verb
        foreach ($key in $d.Fields.Keys) {
            Assert-View ([Windows.Automation.AutomationProperties]::GetName($d.Fields[$key]).Length -gt 0) "Missing accessible name $key"
        }
    }
}
Assert-View (($verbs | Sort-Object -Unique).Count -eq 24) 'Expected 24 distinct operations'
Assert-View ($d.Required -contains 'OutputPath' -and $d.Fields.Checkpoint.Items.Count -eq 9) 'Incomplete stage options'
$d.Action.SelectedIndex=1
$d.Fields.Scenario.SelectedIndex=1
$d.Fields.Before.Text='C:\example\observations.json'
$d.Fields.OutputPath.Text='C:\example\handoff.json'
$options=Get-StewardFormValues
Assert-View ($options.Scenario -eq 'WholeDisk' -and $options.Command -eq 'handoff' -and $options.Action -eq 'export') 'Incorrect scenario'
$d.Area.SelectedIndex=3
$d.Action.SelectedIndex=3
Assert-View (!$d.Fields.ContainsKey('OutputPath') -and $d.Fields.ContainsKey('Online')) 'Task state must be independent'
$d.Area.SelectedIndex=1
$d.Action.SelectedIndex=0
Invoke-Control $d.Run
Assert-View (!$d.Job -and $d.Run.Content -eq '重试') 'Missing folder did not fail closed'
$d.Area.SelectedIndex=4
$fixtures=Join-Path ([IO.Path]::GetTempPath()) ('cangeq-view-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($fixtures)
try {
    foreach ($stage in 'Before','After') {
        $value=if ($stage -eq 'Before') {'1.0'} else {'2.0'}
        $sample=@{
            Schema='cangeq.inspect/1';Scope='all';Privilege='Standard';EndedUtc=[datetime]::UtcNow.ToString('o')
            Rows=@(foreach ($key in 'Notepad3','Git','uv') {
                @{Kind='Software';Key=$key;Scope='Machine';Source='Fixture';Status='Observed';Value=$value}
            })
        }
        $file=Join-Path $fixtures "$stage.json"
        [IO.File]::WriteAllText($file,($sample | ConvertTo-Json -Depth 8))
        $d.Fields[$stage].Text=$file
    }
    Invoke-Control $d.Run
    Assert-View ($d.Job -and !$d.Run.IsEnabled) "Expected async worker · $($d.Summary.Text)"
    Wait-Desk
    Assert-View ($d.Items.Count -eq 3) "Diff report missing · $($d.Summary.Text)"
    $d.Find.Text='Notepad3'
    Assert-View ($d.Rows.Items.Count -eq 1 -and $d.Details.Text.Contains('Notepad3')) 'Filtering or details failed'
    $d.Drawer.IsExpanded=$true
    $d.Details.Height=170
    $d.Fields.Before.Text='C:\sample\before.json'
    $d.Fields.After.Text='D:\sample\after.json'
    $d.Find.Clear()
    Save-Render $window 1100 720 1 'diff-zh'
    Invoke-Control $d.Language
    Assert-View (!$d.Zh -and $d.Items.Count -eq 3 -and $d.Fields.Before.Text -eq 'C:\sample\before.json') 'Language switch lost data'
    Save-Render $window 720 510 2 'diff-en'
    $d.Area.SelectedIndex=1
    $d.Fields.Root.Text=$fixtures
    Invoke-Control $d.Run
    Assert-View ($d.Job -and $d.Cancel.IsEnabled) 'Scan cancellation unavailable'
    Invoke-Control $d.Cancel
    Assert-View ($d.Request.Progress.Cancel) 'Scan cancellation not requested'
    Wait-Desk
    Assert-View ($d.Summary.Text -like '*Partial*Cancelled*') "Partial scan was lost · $($d.Summary.Text)"
    $d.Area.SelectedIndex=5
    $d.Action.SelectedIndex=1
    $d.Fields.Before.Text=Join-Path $fixtures 'Before.json'
    $d.Fields.OutputPath.Text=Join-Path $fixtures 'Handoff.json'
    Invoke-Control $d.Run
    Wait-Desk
    $package=Join-Path $fixtures 'Handoff.json'
    Assert-View ([IO.File]::Exists($package) -and $d.Items.Name -contains 'G0') "Failed to create a handoff · $($d.Summary.Text)"
    $original=[IO.File]::ReadAllText($package)
    Invoke-Control $d.Run
    Wait-Desk
    Assert-View ($d.Run.Content -eq 'Retry' -and [IO.File]::ReadAllText($package) -ceq $original) 'Existing handoff overwritten'
    $d.Action.SelectedIndex=2
    $d.Fields.Bundle.Text=$package
    $d.Fields.After.Text=Join-Path $fixtures 'After.json'
    Invoke-Control $d.Run
    Wait-Desk
    Assert-View ($d.Items.Status -contains 'VersionChanged' -and $d.Items.Status -contains 'NotRun') "Failed to import · $($d.Summary.Text)"
    $d.Action.SelectedIndex=3
    Invoke-Control $d.Info
    Assert-View ($d.Drawer.IsExpanded -and $d.Details.Text -ceq [IO.File]::ReadAllText((Join-Path $root 'docs/stewardship.md'))) 'Missing offline help'
} finally {
    if ($d.Job) { Stop-StewardWork; Wait-Desk }
    $window.Close()
    foreach ($file in 'Before.json','After.json','Handoff.json') {
        [IO.File]::Delete((Join-Path $fixtures $file))
    }
    [IO.Directory]::Delete($fixtures,$false)
}
Write-Output "PASS $count Stewardship GUI assertions"

# Keep the live examples, CLI and catalog in sync. Before publication only
# the already public releases may have links. Activation must switch all URLs.
$startCount=$count
$page=[IO.File]::ReadAllText((Join-Path $root 'index.html'))
$catalog=Get-Content (Join-Path $root 'config/packages.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$tag='v2026.12.0-beta.3'
Assert-View ($page.Contains('id="architecture" class="layout-preview" data-version="v'+$catalog.CatalogVersion+'"') -and $tag -ceq ('v'+$catalog.CatalogVersion) -and $page.Contains('A2=BLOCKED')) 'Public Architecture download, warning and catalog identity'
$asset="cangeq-$tag-windows.zip"
$repository='https://github.com/styayur/cangeq'
$downloads="$repository/releases/download"
$packages=@([regex]::Matches($page,'data-package="([^"]+)" data-id="([^"]+)" data-source="([^"]+)"'))
Assert-View ($packages.Count -ge 1 -and !$page.Contains('Visual Studio Code')) 'Missing catalog example'
foreach ($match in $packages) {
    $name=$match.Groups[1].Value
    $found=@($catalog.Packages | Where-Object Key -CEQ $name)
    Assert-View ($found.Count -eq 1 -and $found[0].Id -ceq $match.Groups[2].Value -and $found[0].Source -ceq $match.Groups[3].Value) 'Unrecognized package identity'
    Assert-View ($page.Contains(".\cangeq.ps1 plan -Package $name -Offline -Json")) 'Package command mismatch'
}
Assert-View ($page.Contains('id="architecture-beta" data-version="'+$tag+'"')) 'Incorrect site release identity'
Assert-View ($page.Contains('.\cangeq.ps1 inspect storage') -and $page.Contains('.\cangeq-GUI.cmd -Steward')) 'Missing read-only quick start'
$launcher=Get-Content (Join-Path $root 'cangeq-GUI.cmd') -Raw
Assert-View ($launcher.Contains('pane=-Steward') -and $launcher.Contains('ui\Whinset.Gui.ps1')) 'Launcher switch unavailable'
$expected=@(
    "$downloads/v2026.12.0-beta.2/cangeq-v2026.12.0-beta.2-windows.zip","$downloads/v2026.12.0-beta.2/SHA256SUMS.txt",
    "$downloads/v2.6.0/Whinset-v2.6.0.zip","$downloads/v2.6.0/SHA256SUMS.txt",
    "$downloads/v2026.12.0-beta.1/cangeq-v2026.12.0-beta.1-windows.zip","$downloads/v2026.12.0-beta.1/SHA256SUMS.txt"
)
if ($page.Contains('id="beta-zip"')) {
    $expected+=@("$downloads/$tag/$asset","$downloads/$tag/SHA256SUMS.txt")
    Assert-View ($page.Contains("$repository/releases/tag/$tag") -and !$page.Contains('No download yet')) 'Release activation is incomplete'
} else {
    Assert-View ($page.Contains('No download yet') -and !$page.Contains("$repository/releases/tag/$tag")) 'Unpublished release promoted'
}
$actual=@([regex]::Matches($page,'href="([^"]+/releases/download/[^"]+)"') | ForEach-Object { $_.Groups[1].Value })
Assert-View (!(Compare-Object $expected $actual -CaseSensitive)) 'Unexpected release asset or missing link'
Write-Output "PASS $($count-$startCount) website assertions"
