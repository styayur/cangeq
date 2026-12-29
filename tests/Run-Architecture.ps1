#requires -Version 5.1
param([string]$Screenshots='')
$ErrorActionPreference='Stop'
$repo=Split-Path $PSScriptRoot -Parent
. "$repo\scripts\Architecture.ps1"
. "$repo\scripts\Steward.ps1"
$countChecks=0
function Confirm-Architecture($Condition,$Label) {
    if (!$Condition) { throw "Failed: $Label" }
    $script:countChecks++
    Write-Output "PASS $Label"
}
function Deny-Architecture([scriptblock]$Action,$Label) {
    $bad=$false
    try { $null=& $Action } catch { $bad=$true }
    Confirm-Architecture $bad $Label
}
$fixture=Join-Path ([IO.Path]::GetTempPath()) ('cangeq-architecture-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($fixture)
$previous=$env:CANGEQ_ACCESS_BINDINGS
try {
    # No fixture path under a disallowed drive may reach even the mount reader.
    & {
        $env:CANGEQ_ACCESS_BINDINGS='X='+('1'*64)+';Y='+('2'*64)
        $calls=[Collections.ArrayList]::new()
        function Get-CangeqVolumeProof([string]$Letter) {
            [void]$calls.Add($Letter)
            [pscustomobject]@{Device=$device;Binding=$bindings[$Letter]}
        }
        $device='one device';$bindings=@{X='1'*64;Y='2'*64}
        Deny-Architecture { Resolve-StewardPath 'Z:\refused\report.json' } 'denied before any volume probe'
        Confirm-Architecture ((Get-StewardPathState 'Z:\refused') -eq 'NotRun' -and !$calls.Count) 'no inspection probe'
        Assert-CangeqAccess 'X:\work';Assert-CangeqAccess 'Y:\store'
        Confirm-Architecture ($calls.Count -eq 2) 'same disk with two bound volumes'
        $bindings.X=$bindings.Y
        Deny-Architecture { Assert-CangeqAccess 'X:\work' } 'reused letter'
        $bindings.Y='1'*64
        Deny-Architecture { Assert-CangeqAccess 'Y:\store' } 'remapped volume'
        $bindings.Y='2'*64;$device=''
        Deny-Architecture { Assert-CangeqAccess 'Y:\store' } 'unidentified hardware'
        $env:CANGEQ_ACCESS_BINDINGS='E='+('1'*64);$device='test';$bindings.E='1'*64
        Assert-CangeqAccess 'E:\synthetic'
        Confirm-Architecture ($calls[-1] -eq 'E') 'healthy synthetic letter can be explicitly bound'
    }
} finally { $env:CANGEQ_ACCESS_BINDINGS=$previous }
$inv=[pscustomobject]@{Software=@(
    [pscustomobject]@{Key='Notepad3';Version='1.0';Decision='Recommend'},
    [pscustomobject]@{Key='Git';Version='2.0';Decision='Recommend'},
    [pscustomobject]@{Key='uv';Version='0.9';Decision='Recommend'},
    [pscustomobject]@{Key='Chrome';Version='9';Decision='Confirm'}
)}
$portable=New-CangeqProfile $inv -Templates Essential,Developer,Creator,Academic,Custom
$portable.Later=@('Chrome','SevenZip')
$path="$fixture\portable 中文 profile.json"
$envelope=New-CangeqEnvelope $portable
Write-StewardJson $path $envelope
$copy=Read-CangeqProfile $path $envelope.Sha256
Confirm-Architecture ($copy.Now.Count -eq 2 -and $copy.Development.Count -eq 1 -and $copy.Folders -contains 'Library\papers') 'template merge and exact choices'
Deny-Architecture { Read-CangeqProfile $path ('0'*64) } 'independent digest'
Deny-Architecture { Write-StewardJson $path $envelope } 'preserve previous file'
$changed=Update-CangeqProfile $portable ([pscustomobject]@{Software=@([pscustomobject]@{Decision='Recommend';Version='2.1';Key='Git'})})
Confirm-Architecture ($changed.Changes.Count -eq 3 -and $changed.Profile.Now -contains 'Notepad3') 'refresh retains choices and reports removals'
foreach ($malformed in '..\out','folder\..\path','\\example\share','folder:stream','~1','foo.exe','NUL','AppData','A\COM1','a/b','%temp%','file.','Git','tools\extra') {
    $copy.Locations=@("Notepad3=$malformed")
    Deny-Architecture { Test-CangeqProfile $copy } "invalid or conflicting location $malformed"
}
$copy.Locations=@('Chrome=Browser')
Deny-Architecture { Test-CangeqProfile $copy } 'no native location override'
$copy.Locations=@('Notepad3=Editors\Notepad3')
$copy.Roots[0]='Apps=Software'
Test-CangeqProfile $copy
$fake=ConvertFrom-StewardJson $envelope.Payload
$fake|Add-Member NoteProperty Command 'unexpected'
$payload=$fake|ConvertTo-Json -Depth 6 -Compress
Write-StewardJson "$fixture\bad.json" ([ordered]@{Schema=$envelope.Schema;Sha256=Get-StewardPayloadDigest $payload;Payload=$payload})
Deny-Architecture {Read-CangeqProfile "$fixture\bad.json"} 'recomputed digest cannot carry commands'
[IO.File]::WriteAllBytes("$fixture\large.json",[byte[]]::new(131073))
Deny-Architecture {Read-CangeqProfile "$fixture\large.json"} 'size bound'
$mod=Import-Module "$repo\src\Whinset.psd1" -PassThru -Force
$volume=[pscustomobject]@{Drive='F:\';VolumeId='a'*64;FileSystem='NTFS';Removable=$false;FreeGB=318}
$other=[pscustomobject]@{Drive='G:\';VolumeId='b'*64;FileSystem='NTFS';Removable=$false;FreeGB=80}
$layout=& $mod {param($p,$d,$pin) New-CangeqLayout $p $d @{Library=$pin} @($p.Now+$p.Development+$p.Later)} $copy $volume $other
Confirm-Architecture ($layout.Apps.Desired -contains 'F:\Software\Editors\Notepad3' -and $layout.Roots.Runtime -eq 'F:\Software\runtimes') 'parent and application override'
Confirm-Architecture ($layout.Environment.Desired -contains 'F:\cache\uv' -and $layout.Environment.Desired -contains 'F:\Software\runtimes\Python') 'derived uv directories'
Confirm-Architecture ($layout.Blueprint.Directories.Path -contains 'G:\library\papers' -and ($layout.Apps|Where-Object Key -eq Chrome).Mode -eq 'Vendor') 'pin preserved and vendor destination unknown'
$testCommands="$fixture\sample-bin"
[void][IO.Directory]::CreateDirectory($testCommands)
[IO.File]::WriteAllText("$testCommands\node.exe",'never execute')
& $mod {
    param($path)
    $runtime=[pscustomobject]@{Runtime=@{NodeVersion='24';PnpmVersion=''};Settings=@{Selection=@{ConfigureEnvironment=$true;Packages=@('fnm')}}}
    if (@(Get-CangeqMachineConflicts $runtime $path).Count -ne 1) {throw 'Machine command precedence not detected.'}
    $runtime.Runtime=@{}
    if (@(Get-CangeqMachineConflicts $runtime $path).Count) {throw 'Unrelated tools blocked.'}
    $op=@{Action='install';InstallLocation='F:\sample'}
    foreach ($mode in 'Request','ToolManaged','Vendor') {
        if (!(Get-CangeqLocationPause $mode $op $true) -or (Get-CangeqLocationPause $mode $op $false)) {throw 'Location policy'}
    }
    if (Get-CangeqLocationPause ManagedCopy $op $true) {throw 'Managed copy paused'}
    $op.InstallLocation=''
    if (!(Get-CangeqLocationPause ManagedCopy $op $true)) {throw 'Unknown destination allowed'}
    $op.Action='none'
    if (Get-CangeqLocationPause Reuse $op $true) {throw 'Verified reuse was paused'}
} $testCommands
Write-Output 'PASS PATH precedence and strict location cases'
$sample=[ordered]@{Schema='cangeq.inspect/1';Privilege='Standard';Scope='all';EndedUtc=[datetime]::UtcNow.AddDays(-40).ToString('o')
    SystemDrive='C:';Sources=@(@{Name='Files';Status='Partial'});Rows=@();Volumes=@()}
Write-StewardJson "$fixture\baseline.json" $sample
Write-StewardJson "$fixture\needs.json" @{Schema='cangeq.needs/1';Pending=@('external input');Gates=@(0..5|ForEach-Object {@{Id="G$_";Status='Verified';Reason='Fixture only'}})}
$report=Invoke-Steward @{Command='handoff';Action='export';Before="$fixture\baseline.json";Scenario='WholeDisk';OutputPath="$fixture\handoff.json"}
Confirm-Architecture ($report.ManualOpen -eq 0 -and !$report.EraseAuthorized -and $report.Blockers -contains 'ProjectsNotChecked' -and $report.Blockers -contains 'ExpiredOrFuture' -and $report.Blockers -contains 'IndependentReadbackUnverified') 'six declarations cannot clear missing, aged or independent evidence'
Deny-Architecture {Invoke-Steward @{Command='handoff';Action='record';InputPath="$fixture\handoff.json";Checkpoint='T3';After="$fixture\baseline.json";OutputPath="$fixture\skip.json"}} 'out-of-order checkpoint'
& {
    . "$repo\scripts\StewardProjects.ps1"
    function Get-StewardBatch($Entries,$Budget,$Network,$Discover) {
        if ($Entries.Count -gt 64) {throw 'Oversized batch.'}
        foreach ($entry in $Entries) {
            $n=$entry.Index
            $issues=@('SharedHistory','CrossVolume','Offline','PendingDelta','TreeEquivalent','Branch','Stash','Lfs','Submodule','MissingInput','RequestLimit','Expired')
            [pscustomobject]@{Path=$entry.Path;History="history-$([math]::Floor($n/2))";Repository='';Issues=@($issues[$n%12]);Status=$(if($n%12 -eq 3){'PendingDelta'}else{'Undetermined'})}
        }
    }
    $targets=@(foreach ($n in 0..95) { @{Path="$fixture\p$n";Index=$n} })
    Write-StewardJson "$fixture\manifest.json" @{SchemaVersion=1;Projects=$targets}
    $r=Invoke-StewardProjects @{InputPath="$fixture\manifest.json";Action='recovery-plan'}
    $r.Rows[-1].Targets[-1].Issues=@('RequestLimit')
    $retry=$r.Rows[-1].Targets[-1].Path
    Write-StewardJson "$fixture\previous.json" $r
    $again=Invoke-StewardProjects @{InputPath="$fixture\manifest.json";Before="$fixture\previous.json";Action='recovery-plan'}
    Confirm-Architecture ($again.TotalTargets -eq 96 -and $again.Batches[0].Retry -contains $retry) 'recheck with previous budget gaps first'
    Confirm-Architecture ($r.TotalTargets -eq 96 -and $r.TotalProjects -eq 48 -and $r.Batches.Count -eq 2 -and $r.Batches[1].Count -eq 32 -and @($r.Rows|Where-Object Status -eq PendingDelta).Count -eq 8) 'synthetic aggregation of 96 targets with shared histories and issue labels'
}
. "$repo\ui\Architecture.ps1" -NoShow -Restore -ProfilePath $path
function Press-ArchitectureButton($button) {
    $button.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
    if($state.Error){throw "$($c.Status.Text) $($state.Error)"}
}
Press-ArchitectureButton $c.Restore
Confirm-Architecture ($state.View -eq 'Edit' -and !$c.Volume.SelectedItem -and !$state.Hash) 'offline WPF import, no previous drive or consent'
Confirm-Architecture (!$c.Configure.IsChecked -and $c.RuntimeHint.Text -match '旧方案|Legacy') 'legacy profile prompts for explicit setup'
$c.Configure.IsChecked=$true
Press-ArchitectureButton $c.Configure
$c.NodeVersion.Text='24'
$c.PnpmVersion.Text='12.31.0'
$c.PythonVersion.Text='3.13'
$c.Strict.IsChecked=$true
$intent=ConvertFrom-StewardJson (Get-ArchitectureExport).Payload
$updated=(Update-CangeqProfile $intent $inv).Profile
Set-ArchitectureProfile $updated
Confirm-Architecture ($c.Configure.IsChecked -and $c.Strict.IsChecked -and $c.PythonVersion.Text -eq '3.13' -and $c.NodeVersion.Text -eq '24' -and $c.PnpmVersion.Text -eq '12.31.0' -and !$state.Install) 'preserve configuration intent across export, refresh and import without authority'
$state.Hash='reviewed';$state.Install=@{Hash='reviewed'}
$c.NodeVersion.Text='22'
Confirm-Architecture (!$state.Hash -and !$state.Install) 'runtime edits discard consent'
$c.Configure.IsChecked=$false
$disabled=ConvertFrom-StewardJson (Get-ArchitectureExport).Payload
Confirm-Architecture ($disabled.Configure -is [bool] -and !$disabled.Configure) 'explicit tools-only survives export'
$disabled.Configure='false'
Deny-Architecture { Test-CangeqProfile $disabled } 'reject imported truthy strings'
$updated.PnpmVersion='latest --global'
Deny-Architecture {Test-CangeqProfile $updated} 'reject command-shaped package versions'
Set-ArchitectureProfile (Read-CangeqProfile $path)
$state.Volumes=@($volume,$other)
$c.Volume.DisplayMemberPath='Drive';$c.Volume.ItemsSource=$state.Volumes;$c.Volume.SelectedIndex=0
Update-ArchitectureTree Apps
$c.Relative.Text='Software'
Press-ArchitectureButton $c.Change
Update-ArchitectureTree Notepad3
$c.Relative.Text='Editors\Notepad3'
Press-ArchitectureButton $c.Change
Confirm-Architecture ($c.FullPath.Text -ceq 'F:\Software\Editors\Notepad3') 'WPF parent and package interaction'
Press-ArchitectureButton $c.Undo
Confirm-Architecture ($c.FullPath.Text -ceq 'F:\Software\Notepad3') 'undo last change'
$c.Later.IsChecked=$true
Press-ArchitectureButton $c.Later
Confirm-Architecture (@(Get-SelectedKeys).Count -eq 5) 'optional selection'
$saved=Get-ArchitectureExport
$picked=ConvertFrom-StewardJson $saved.Payload
Confirm-Architecture ($picked.Groups.Count -eq 3 -and !$picked.PSObject.Properties['Bindings']) 'group choices exported separately from machine authority'
Update-ArchitectureTree Notepad3
Press-ArchitectureButton $c.Locate
Confirm-Architecture ($state.Page -eq 2 -and $state.Item.Key -eq 'Notepad3') 'folder to application'
Press-ArchitectureButton $c.Locate
Confirm-Architecture ($state.Page -eq 1 -and $state.Item.Key -eq 'Notepad3') 'application to folder'
Press-ArchitectureButton $c.Language
Confirm-Architecture ($c.Title.Text -in 'Folders','目录规划') 'localized title'
function Save-ArchitectureFrame($name,$width,$height,$scale) {
    Set-ArchitectureNavigation $width
    $win.Content.Measure([Windows.Size]::new($width,$height))
    $win.Content.Arrange([Windows.Rect]::new(0,0,$width,$height))
    $win.Content.UpdateLayout()
    if($state.View -eq 'Edit') {Confirm-Architecture ($c.Tree.ActualHeight -gt 42 -and $c.Properties.ActualHeight -gt 100) "visible editor $name"}
    $frame=[Windows.Media.Imaging.RenderTargetBitmap]::new($width*$scale,$height*$scale,96*$scale,96*$scale,[Windows.Media.PixelFormats]::Pbgra32)
    $frame.Render($win.Content)
    $png=[Windows.Media.Imaging.PngBitmapEncoder]::new()
    $png.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($frame))
    $stream=[IO.MemoryStream]::new()
    try {
        $png.Save($stream)
        Confirm-Architecture ($stream.Length -gt 9000) "offscreen WPF $name"
        if ($Screenshots) {
            $out=[IO.File]::Open("$Screenshots\$name.png",'CreateNew','Write')
            try { $stream.WriteTo($out) } finally { $out.Dispose() }
        }
    } finally { $stream.Dispose() }
}
foreach ($scale in 1,1.25,1.5,2) {
    $state.Mode=if ($scale -in 1,1.5) {'Light'}else{'Dark'}
    $state.English=$scale -gt 1.25
    Set-ArchitectureTheme;Set-ArchitectureLanguage;Update-ArchitectureTree Notepad3
    $width=if($scale -in 1.25,1.5){780}else{1220}
    Save-ArchitectureFrame "layout-$scale" $width 840 $scale
}
$state.Mode='Contrast';Set-ArchitectureTheme
$c.Search.Text='missing fixture'
Confirm-Architecture ($c.Tree.Items.Count -eq 0 -and !$c.Properties.IsEnabled) 'empty filter clears stale item'
Save-ArchitectureFrame 'empty-contrast' 920 840 1
$c.Search.Clear()
Update-ArchitectureTree Notepad3
$c.Relative.Text='..\blocked'
$c.Change.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
Confirm-Architecture ([bool]$state.Error -and $c.Status.Text -match 'Reserved') 'visible rejected path'
Save-ArchitectureFrame 'denied' 1090 840 1
$state.Error=''
$state.Mode='Dark';Set-ArchitectureTheme
$c.Relative.Text=('LongFolder\'*9)+'Editor'
Press-ArchitectureButton $c.Change
Confirm-Architecture ($c.FullPath.Text.Length -gt 100) 'copy full long destination'
Save-ArchitectureFrame 'long-path' 780 820 1.25
Set-ArchitectureView Result
$c.Log.Text="Cancelled · package:Git"+[Environment]::NewLine+"No installer started"
$c.Status.Text='Review again to retry missing items.'
Save-ArchitectureFrame 'interrupted-synthetic' 920 780 1
$c.FilePath.Clear()
$state.Mode='Light';Set-ArchitectureTheme;Show-ArchitecturePage 0
Save-ArchitectureFrame 'home' 1140 730 1
$win.Close()
$priorPreview=$env:CANGEQ_PREVIEW_ONLY
try {
    $env:CANGEQ_PREVIEW_ONLY='1'
    . "$repo\ui\Architecture.ps1" -NoShow -Restore -ProfilePath $path
    Confirm-Architecture ($state.View -eq 'Edit' -and !$c.Refresh.IsEnabled -and !$c.Save.IsEnabled -and !$c.Apply.IsEnabled -and !$state.Volumes.Count) 'profile-only mode has no device discovery or writes'
    Deny-Architecture {Start-ArchitectureJob Volumes} 'no preview worker'
    $win.Close()
} finally { $env:CANGEQ_PREVIEW_ONLY=$priorPreview }
Write-Output "$countChecks Architecture assertions. No deployment or remote verification."
$global:LASTEXITCODE=0
