#requires -Version 5.1
param([ValidateRange(0,1000000)][int]$StressEntries=0)
$ErrorActionPreference='Stop'
$repo=Split-Path $PSScriptRoot -Parent
. (Join-Path $repo 'scripts/Steward.ps1')
. (Join-Path $repo 'scripts/StewardInspect.ps1')
. (Join-Path $repo 'scripts/StewardStorage.ps1')
$script:passed=0
function Assert-Check($Result,$Label) {
    if (!$Result) {throw "Failed: $Label"}
    $script:passed++
    Write-Output "PASS $Label"
}
function Assert-Rejected([scriptblock]$Run,$Label) {
    $rejected=$false
    try {$null=& $Run} catch {$rejected=$true}
    Assert-Check $rejected $Label
}
$temp=if ($env:RUNNER_TEMP) {$env:RUNNER_TEMP} else {[IO.Path]::GetTempPath()}
$temp=Resolve-StewardPath $temp -Directory
$case=Join-Path $temp ('cangeq-observe-'+[guid]::NewGuid().ToString('N'))
$work="$case\中文项目"
$bin="$case\persistent"
$agent="$case\process"
$loop="$work\build\loop"
try {
    foreach ($folder in "$work\build",$bin,$agent) { [void][IO.Directory]::CreateDirectory($folder) }
    foreach ($folder in $bin,$agent) {[IO.File]::WriteAllBytes("$folder\node.exe",[byte[]](1,2,3))}
    $rows=@(Get-StewardRuntimeRows $bin '' $agent)
    $node=@($rows | Where-Object Key -eq node)
    Assert-Check ($node.Count -eq 2 -and $node[0].Value -eq "$agent\node.exe" -and $node[1].Value -eq "$bin\node.exe") 'process and persistent candidates differ without executing EXEs'
    Assert-Check (($rows | Where-Object Scope -eq Terminal).Status -eq 'NotRun') 'no claim about an ordinary shell'
    Assert-Check ((Get-StewardPathState "$work\absent") -eq 'Missing') 'missing path'
    Assert-Check ((Get-StewardPathState '\\untrusted.invalid\path') -eq 'NotRun') 'UNC rejected lexically'
    $parts=@(
        @{DriveLetter='C';DiskNumber=1;PartitionNumber=1}
        @{DriveLetter='D';DiskNumber=1;PartitionNumber=2}
        @{DriveLetter='F';DiskNumber=2;PartitionNumber=1;IsOffline=$true}
        @{DriveLetter='G';DiskNumber=3;PartitionNumber=1}
    )
    $vols=@(foreach ($letter in 'C','D','F','G','H') {@{DriveLetter=$letter;UniqueId="fake-$letter";SizeRemaining=20;Size=40}})
    $devices=@(@{Number=1;UniqueId='one';BusType=17},@{Number=3;UniqueId='two';BusType=17})
    $map=@(Get-StewardTopology $vols $parts $devices)
    Assert-Check ($map[0].DiskId -and $map[0].DiskId -eq $map[1].DiskId -and $map[0].VolumeId -ne $map[1].VolumeId) 'same physical C and D, distinct volumes'
    Assert-Check ($map[2].Status -eq 'Offline' -and $null -eq $map[2].FreeBytes -and $map[3].DiskId -ne $map[0].DiskId -and $map[4].Status -eq 'Partial') 'offline, distinct disk and unknown mapping'
    & {
        function Get-StewardVolumeData {$map}
        function Get-StewardRoles {New-StewardObservation Role Projects $work Synthetic Effective}
        function Get-StewardFolderRows {throw [UnauthorizedAccessException]::new('private reason')}
        function Get-StewardRegistryRows {}
        function Get-StewardPointerRows {}
        $private=Invoke-StewardInspect @{Action='storage'}
        $public=Invoke-StewardInspect @{Action='storage';Share=$true}
        $public.PSObject.Properties.Remove('OutsideRoots')
        $summary=$public|ConvertTo-Json -Depth 10
        $denied=$private.Sources|Where-Object Name -eq Folders
        Assert-Check ($denied.Status -eq 'Denied' -and $null -eq $denied.Count) 'access denied is not zero'
        Assert-Check (!$summary.Contains($map[0].DiskId) -and !$summary.Contains('private reason') -and !$summary.Contains('中文项目') -and $private.Network -eq 'Offline') 'share excludes identities, paths and error text'
        Assert-Check ($private.OutsideRoots -contains $work) 'reported locations cannot receive report'
    }
    & {
        function Get-StewardRegistryRows($Hive,$Path,$Kind,$Scope) {
            if ($Kind -in 'Uninstall','Appx' -and $Scope -eq 'User') {New-StewardObservation Software 'Notepad3' '1.0' $Kind $Scope}
        }
        $software=Invoke-StewardInspect @{Action='software'}
        Assert-Check ($software.Rows.Count -eq 2 -and $software.Rows[0].CatalogHints -contains 'winget:Rizonesoft.Notepad3' -and $software.Rows[1].Status -eq 'Partial') 'catalog discovery hint and competing registration retained'
    }
    $text=[string]([IO.File]::ReadAllText((Join-Path $repo 'scripts/StewardInspect.ps1')))
    Assert-Check ($text -notmatch 'Start-Process|Invoke-Expression|Invoke-WebRequest|Invoke-RestMethod|Set-Item|SetValue\(|Add-Type|WinGet\.exe|Invoke-Whinset|Start-Transcript|System\.Net\.|\.WriteAll') 'static product boundary: no installer, child launcher, registry setter, session log or network API'
    $file="$work\build\sample.bin"
    [IO.File]::WriteAllBytes($file,[byte[]]::new(8192))
    $before=(Get-FileHash -LiteralPath $file).Hash
    $null=New-Item -ItemType HardLink -Path "$work\alias.bin" -Target $file
    $inputFile="$case\roots.json"
    Write-StewardJson $inputFile @{Roots=@($work,$work,"$work\build"); Tasks=@(@{Id='sample';Path=$work})}
    $scan=Invoke-Steward @{Command='capacity';Action='scan';InputPath=$inputFile;OutputPath="$case\before.json"}
    Assert-Check ($scan.Status -eq 'Observed' -and $scan.Roots.Count -eq 1 -and $scan.LogicalBytes -eq 8192 -and $scan.SharedLinks -eq 2 -and $null -eq $scan.EstimatedReclaimableBytes) 'nested roots, duplicate and hard link counted once'
    Assert-Check (![Cangeq.CapacityScan]::HasSingleLink($file) -and [Cangeq.CapacityScan]::HasSingleLink($inputFile)) 'hard link identity for shared data checks'
    Assert-Check ($scan.TaskUsage[0].Task -eq 'sample' -and $scan.TaskUsage[0].ObservedBytes -eq $scan.AllocatedBytes) 'allocated task breakdown'
    Assert-Check (($before -eq (Get-FileHash -LiteralPath $file).Hash) -and [IO.Directory]::GetFileSystemEntries($work).Count -eq 2) 'no fixture changes from scan'
    Assert-Rejected {Invoke-Steward @{Command='capacity';Action='scan';Root="$work\sessions\sample"}} 'direct session root excluded before access'
    Assert-Rejected {Invoke-Steward @{Command='capacity';Action='scan';Root=$work;OutputPath="$case\before.json"}} 'refuse overwrite'
    Assert-Rejected {Invoke-Steward @{Command='capacity';Action='scan';InputPath=$inputFile;OutputPath="$work\bad.json"}} 'reject output inside roots'
    [IO.File]::WriteAllBytes("$work\pending.txt",[byte[]]::new(30))
    $second=Invoke-Steward @{Command='capacity';Action='scan';Root=$work;OutputPath="$case\after.json"}
    $diff=Invoke-Steward @{Command='capacity';Action='compare';Before="$case\before.json";After="$case\after.json"}
    Assert-Check ($diff.Status -eq 'Comparable' -and $diff.Rows[0].Delta -eq 30) 'comparable growth'
    $second.VolumeIds[0]='replacement'
    $different=Compare-StewardCapacity $scan $second
    Assert-Check ($different.Status -eq 'Incomparable' -and $null -eq $different.Rows[0].Delta) 'drive letter reused'
    $partial=Invoke-Steward @{Command='capacity';Action='scan';Root=$work;MaxEntries=1}
    Assert-Check ($partial.StopReason -eq 'MaxEntries' -and $partial.Entries -eq 1 -and (Compare-StewardCapacity $scan $partial).Status -eq 'Incomparable') 'entry budget and partial evidence'
    $partial=Invoke-Steward @{Command='capacity';Action='scan';Root=$work;MaxDepth=0}
    Assert-Check ($partial.Status -eq 'Partial' -and $partial.Gaps[0] -match 'MaxDepth') 'depth budget'
    & {
        function Resolve-StewardPath {throw [UnauthorizedAccessException]::new()}
        $denied=Invoke-StewardScan @{Root=$work}
        Assert-Check ($denied.Gaps[0] -match 'Denied' -and $null -eq $denied.AllocatedBytes) 'synthetic access denial retains uncertainty'
    }
    $absent=Invoke-Steward @{Command='capacity';Action='scan';Root="$work\missing"}
    Assert-Check ($absent.Status -eq 'Partial' -and $null -eq $absent.LogicalBytes -and $absent.Gaps[0] -match 'Missing') 'missing root is a gap'
    $cancel=Invoke-Steward @{Command='capacity';Action='scan';Root=$work;Progress=[hashtable]::Synchronized(@{Cancel=$true;Count=0})}
    Assert-Check ($cancel.StopReason -eq 'Cancelled' -and $cancel.Status -eq 'Partial') 'cooperative cancellation'
    $spec=@{DataBytes=50;DownloadBytes=2;UnpackBytes=3;ParallelBuildBytes=10;RollbackBytes=20;ReserveBytes=15;AvailableBytes=90}
    Write-StewardJson "$case\budget.json" $spec
    $budget=Invoke-Steward @{Command='capacity';Action='budget';InputPath="$case\budget.json"}
    Assert-Check ($budget.Status -eq 'Shortfall' -and $budget.MarginBytes -eq -10) 'low headroom and transient peak'
    $spec.Remove('AvailableBytes')
    Assert-Check ((Measure-StewardBudget $spec).Status -eq 'Unknown') 'no assumed free space'
    $spec.DataBytes=-1
    Assert-Rejected {Measure-StewardBudget $spec} 'invalid budget'
    $null=New-Item -ItemType Junction -Path $loop -Target $work
    try {
        $linked=Invoke-Steward @{Command='capacity';Action='scan';Root=$work}
        Assert-Check ($linked.Status -eq 'Partial' -and $linked.Gaps[0] -match 'LinkOrCloud' -and $linked.Entries -lt 10) 'junction loop skipped'
        Assert-Rejected {Write-StewardJson "$loop\bad.json" @{}} 'junction output refused'
    } finally { [IO.Directory]::Delete($loop,$false) }
    if ($PSVersionTable.PSVersion.Major -ge 7) {
        $long="$work\"+('p'*116)+'\'+('q'*116)
        [void][IO.Directory]::CreateDirectory($long)
        [IO.File]::WriteAllText("$long\end.txt",'long')
        $deep=Invoke-Steward @{Command='capacity';Action='scan';Root=$work}
        Assert-Check ($deep.Status -eq 'Observed' -and $deep.LogicalBytes -eq 8226) 'Unicode and >260 character path'
    } else {Write-Output 'NOT RUN long path creation (PowerShell 7 fixture only)'}
    if ($env:GITHUB_ACTIONS -eq 'true' -and $env:RUNNER_ENVIRONMENT -eq 'github-hosted') {
        # Do not upload machine rows, even from an ephemeral hosted runner.
        function Get-GuardState {
            foreach ($scope in 'User','Machine') {
                foreach ($value in 'PATH','CANGEQ_STORAGE_CONFIG','WHINSET_STORAGE_CONFIG','CANGEQ_STATE_ROOT','WHINSET_STATE_ROOT') {
                    $data=[Environment]::GetEnvironmentVariable($value,$scope)
                    "$scope/$value/$(Get-StewardPrivateId $data)"
                }
            }
            foreach ($rootKey in [Microsoft.Win32.Registry]::CurrentUser,[Microsoft.Win32.Registry]::LocalMachine) {
                foreach ($name in 'Run','RunOnce') {
                    $key=$rootKey.OpenSubKey("Software\Microsoft\Windows\CurrentVersion\$name",$false)
                    if (!$key) {continue}
                    try {
                        foreach ($entry in ($key.GetValueNames() | Sort-Object)) {
                            Get-StewardPrivateId ("$($key.Name)/$entry/" + [string]$key.GetValue($entry,'',1))
                        }
                    } finally {$key.Dispose()}
                }
            }
        }
        function Get-OwnedSocketCount {
            # Sample current process ownership only. Never collect addresses or packet content.
            $count=0
            foreach ($class in 'MSFT_NetTCPConnection','MSFT_NetUDPEndpoint') {
                $count+=@(Get-CimInstance -Namespace root/StandardCimv2 -ClassName $class -Filter "OwningProcess = $PID" -Property OwningProcess -OperationTimeoutSec 5 -ErrorAction Stop).Count
            }
            $count
        }
        $guard="$case\managed.json"
        Copy-Item -LiteralPath (Join-Path $repo 'config/genesis.json') -Destination $guard
        $oldLog=$env:WHINSET_SESSION_LOG_ROOT; $oldConfig=$env:WHINSET_STORAGE_CONFIG
        $eventId='cangeq-child-'+[guid]::NewGuid().ToString('N')
        $worker=[powershell]::Create()
        try {
            $env:WHINSET_SESSION_LOG_ROOT="$case\logs"; $env:WHINSET_STORAGE_CONFIG=$guard
            $registryBefore=@(Get-GuardState) -join '|'
            $guardBefore=(Get-FileHash -LiteralPath $guard).Hash
            $original=@([IO.Directory]::GetFileSystemEntries($case) | Sort-Object) -join '|'
            $baseSockets=Get-OwnedSocketCount
            $null=Register-CimIndicationEvent -Query "SELECT * FROM Win32_ProcessStartTrace WHERE ParentProcessID = $PID" -SourceIdentifier $eventId -ErrorAction Stop
            # Prove the observer can see even a short-lived child before checking the product.
            & "$env:SystemRoot\System32\cmd.exe" /d /c 'exit 0'
            $marker=Wait-Event -SourceIdentifier $eventId -Timeout 10
            Assert-Check ($marker.SourceEventArgs.NewEvent.ProcessName -eq 'cmd.exe') 'hosted process observer positive control'
            Remove-Event -EventIdentifier $marker.EventIdentifier
            [void]$worker.AddScript({param($entry)
                $ErrorActionPreference='Stop'
                . $entry
                Invoke-Steward @{Command='inspect';Action='all'}
            }).AddArgument((Join-Path $repo 'scripts/Steward.ps1'))
            $pending=$worker.BeginInvoke()
            $maxSockets=0; $samples=0
            do {
                $maxSockets=[math]::Max([int]$maxSockets,[int](Get-OwnedSocketCount))
                $samples++
                Start-Sleep -Milliseconds 75
            } while (!$pending.IsCompleted)
            $live=$worker.EndInvoke($pending)[0]
            Start-Sleep -Milliseconds 500
            $newChildren=@(Get-Event -SourceIdentifier $eventId -ErrorAction SilentlyContinue)
            Assert-Check (!$newChildren.Count) 'hosted observer started no direct child'
            Assert-Check ($maxSockets -le $baseSockets) "hosted observer no socket count increase in $samples samples"
            Assert-Check (($registryBefore -ceq (@(Get-GuardState) -join '|'))) 'hosted PATH, storage, state, Run and RunOnce unchanged'
            Assert-Check ($guardBefore -ceq (Get-FileHash -LiteralPath $guard).Hash -and $original -ceq (@([IO.Directory]::GetFileSystemEntries($case) | Sort-Object) -join '|')) 'hosted no settings write or session directory'
        } finally {
            Unregister-Event -SourceIdentifier $eventId -ErrorAction SilentlyContinue
            Remove-Event -SourceIdentifier $eventId -ErrorAction SilentlyContinue
            $worker.Dispose()
            $env:WHINSET_STORAGE_CONFIG=$oldConfig; $env:WHINSET_SESSION_LOG_ROOT=$oldLog
        }
        Assert-Check ($live.Schema -eq 'cangeq.inspect/1' -and $live.Volumes.Drive -contains $env:SystemDrive -and $live.Rows.Kind -contains 'Resolution') 'hosted runner offline inventory'
        Assert-Check ($live.Rows.Kind -contains 'Software' -and $live.Rows.Kind -contains 'Role') 'hosted registration and storage layout'
    }
    if ($StressEntries) {
        if ($StressEntries -gt 30000 -and ($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted')) { throw 'Large fixtures require a disposable hosted runner.' }
        if ($StressEntries -gt 30000 -and [IO.DriveInfo]::new($case.Substring(0,3)).AvailableFreeSpace -lt 4GB) { throw 'Insufficient free space.' }
        if ([IO.DriveInfo]::new($case.Substring(0,3)).AvailableFreeSpace -lt 1GB) {throw 'Stress run needs 1 GiB free.'}
        $stress="$case\stress"
        [void][IO.Directory]::CreateDirectory($stress)
        for ($i=0;$i -lt $StressEntries;$i++) {[IO.File]::WriteAllText("$stress\$i.tmp",'sample')}
        $load=Invoke-Steward @{Command='capacity';Action='scan';Root=$stress;MaxEntries=($StressEntries+1);MaxSeconds=1500}
        Assert-Check ($load.Entries -eq $StressEntries -and $load.LogicalBytes -eq 6*$StressEntries -and $load.Status -eq 'Observed') 'bounded load'
        $sync=[hashtable]::Synchronized(@{Cancel=$false;Count=0})
        $run=[powershell]::Create()
        try {
            [void]$run.AddScript({param($entry,$path,$monitor)
                . $entry
                Invoke-Steward @{Command='capacity';Action='scan';Root=$path;Progress=$monitor}
            }).AddArgument((Join-Path $repo 'scripts/Steward.ps1')).AddArgument($stress).AddArgument($sync)
            $job=$run.BeginInvoke()
            while (!$job.IsCompleted -and $sync.Count -lt 128) {Start-Sleep -Milliseconds 1}
            $timer=[Diagnostics.Stopwatch]::StartNew()
            $sync.Cancel=$true
            $stopped=$run.EndInvoke($job)
            $timer.Stop()
            Assert-Check ($stopped[0].StopReason -eq 'Cancelled' -and $stopped[0].Entries -gt 0) 'partial cancellation during load'
            [pscustomobject]@{Engine=$PSVersionTable.PSVersion.ToString();Files=$load.Entries;LogicalBytes=$load.LogicalBytes
                OS=[Environment]::OSVersion.VersionString;Cores=[Environment]::ProcessorCount;Directories=1
                FilesPerSecond=[math]::Round($load.Entries*1000/[math]::Max(1,[double]$load.ElapsedMs),1)
                ScanMs=$load.ElapsedMs;PeakProcessBytes=[Diagnostics.Process]::GetCurrentProcess().PeakWorkingSet64
                CancelAtEntries=$stopped[0].Entries;CancelToResultMs=$timer.ElapsedMilliseconds} | ConvertTo-Json -Compress
        } finally {$run.Dispose()}
    }
    Write-Output "$script:passed checks passed"
} finally {
    $resolved=[IO.Path]::GetFullPath($case)
    if ([IO.Path]::GetDirectoryName($resolved) -eq $temp -and [IO.Path]::GetFileName($resolved) -match '^cangeq-observe-[a-f0-9]{32}$' -and [IO.Directory]::Exists($resolved)) {
        if ([IO.Directory]::Exists($loop)) {[IO.Directory]::Delete($loop,$false)}
        [IO.Directory]::Delete($resolved,$true)
    }
}
