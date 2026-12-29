#requires -Version 5.1
# No shell discovery or machine inventory in the local fixtures.
$ErrorActionPreference='Stop'
$homeDir=Split-Path $PSScriptRoot -Parent
. "$homeDir/scripts/Steward.ps1"
$work=Join-Path ([IO.Path]::GetTempPath()) ('cangeq-review-'+[guid]::NewGuid().ToString('N'))
$old=[IO.Directory]::CreateDirectory("$work\old").FullName
$new=[IO.Directory]::CreateDirectory("$work\new").FullName
$script:count=0
function Confirm-Sample($Value,$Label) {
    if (!$Value) { throw "Failed $Label" }
    $script:count++
    "PASS $Label"
}
function Confirm-Blocked([scriptblock]$Operation,$Label) {
    $blocked=$false
    try { $null=& $Operation } catch { $blocked=$true }
    Confirm-Sample $blocked $Label
}
function New-SampleRow($Kind,$Key,$Value,$Scope='Machine',$Source='Test',$Status='Observed') {
    [pscustomobject]@{Kind=$Kind;Key=$Key;Value=$Value;Scope=$Scope;Source=$Source;Status=$Status}
}
function New-SampleSnapshot {
    [pscustomobject]@{
        Schema='cangeq.inspect/1'; Privilege='Standard'; Scope='all'; EndedUtc=[datetime]::UtcNow.ToString('o')
        SystemDrive='C:'; Volumes=@(
            @{Drive='C:';VolumeId='C-01';DiskId='one';Status='Observed';Partition=1}
            @{Drive='D:';VolumeId='D-01';DiskId='one';Status='Observed';Partition=2}
        )
        Rows=@(
            New-SampleRow Software Example 2.0
            New-SampleRow Software Editor '1.2'
            New-SampleRow Path 0 'D:\stable'
            New-SampleRow Resolution node 'D:\bin\node.exe' Process
            New-SampleRow Pointer OldHome 'D:\old'
            New-SampleRow Task Job 'Active'
            New-SampleRow Folder Docs 'D:\docs'
            New-SampleRow WSL Demo 'D:\wsl\ext4.vhdx'
            New-SampleRow Volume 'D:' 'D-01'
        )
    }
}
try {
    $before=New-SampleSnapshot
    $after=New-SampleSnapshot
    $before.Rows+=@(New-SampleRow Software IdenticalName '1.0')
    $after.Rows+=@(New-SampleRow Software IdenticalName '1.0')
    $before.Rows[-1] | Add-Member NoteProperty PackageId 'Test.Old'
    $after.Rows[-1] | Add-Member NoteProperty PackageId 'Test.New'
    $after.Rows[0].Value='2.0.0'
    $after.Rows[1].Value='2.1'
    $after.Rows[2].Value='C:\Temp\tools'
    $after.Rows[3].Value='D:\agent\node.exe'
    $after.Rows[4].Status='Missing'
    $after.Rows[5].Source='Other'
    $after.Rows[6].Value='D:\newdocs'
    $after.Rows+=@(New-SampleRow Software Editor '3.1' Machine Store)
    $a="$old\a.json"; $b="$new\b.json"
    Write-StewardJson $a $before
    Write-StewardJson $b $after
    $first=& "$homeDir/cangeq.ps1" diff -Before $a -After $b -Json
    $second=& "$homeDir/whinset.ps1" diff -Before $a -After $b -Json
    $diff=$first | ConvertFrom-Json
    Confirm-Sample ($diff.Comparable -and $first -ceq $second) 'stable comparison across CLI names'
    foreach ($state in 'Equivalent','Conflict','Missing','SourceChanged','IdentityChanged') {
        Confirm-Sample ($diff.Rows.Status -contains $state) $state
    }
    Confirm-Sample ($diff.Rows.Impact -like 'Temporary*') 'temporary directory in persistent PATH'
    Confirm-Sample ($diff.Rows.Impact -like 'Process*') 'injected runtime'
    $policy=@{
        Schema='cangeq.policy/1';Public=@(New-SampleRow Path 0 'D:\first')
        Scenario=@(New-SampleRow Path 0 'D:\second')
        Private=@(New-SampleRow Path 0 'D:\approved')
        Device=@(@{Kind='Software';Key='Example';Scope='Machine';Source='Test';Value='1.0';VersionPolicy='AutoUpdate'})
        Exceptions=@(@{Kind='Path';Key='0';Scope='Machine';Source='Test';Value='C:\Temp\tools';Reason='test';UntilUtc='2001-01-01T00:00:00Z'})
    }
    Write-StewardJson "$new\policy.json" $policy
    $plan=Invoke-Steward @{Command='reconcile';Action='plan';InputPath="$new\policy.json";After=$b}
    Confirm-Sample ($plan.Overrides.Count -eq 2 -and $plan.Rows.Before -contains 'D:\approved') 'policy precedence and trace'
    Confirm-Sample ($plan.Rows.Exception -contains 'Expired' -and $plan.Rows.Status -contains 'WithinPolicy') 'expired exception and permitted software upgrade'
    $policy.Exceptions[0].UntilUtc=[datetime]::UtcNow.AddDays(2).ToString('o')
    Write-StewardJson "$new\valid.json" $policy
    $plan=Invoke-Steward @{Command='reconcile';Action='plan';InputPath="$new\valid.json";After=$b}
    Confirm-Sample ($plan.Rows.Status -contains 'Excepted' -and $plan.ReviewOnly) 'bounded exception cannot execute'
    $after.Privilege='Administrator'
    $after.EndedUtc='2000-01-01T00:00:00Z'
    Write-StewardJson "$new\stale.json" $after
    $d=Invoke-Steward @{Command='diff';Before=$a;After="$new\stale.json"}
    Confirm-Sample (!$d.Comparable -and $d.Reasons -contains 'Privilege' -and $d.Reasons -contains 'ExpiredOrFuture') 'scope and age gate'
    $needs=@{Schema='cangeq.needs/1'; Workflows=@('Git','editor');Pending=@('toolchain');UniqueData=@('lab notes')
        Gates=@(@{Id='G0';Status='Verified';Reason='Synthetic readback'},@{Id='G1';Status='Failed';Reason='No compiler'})}
    Write-StewardJson "$old\needs.json" $needs
    $opts=@{Command='handoff';Action='impact';Scenario='WholeDisk';Before=$a;InputPath="$old\needs.json"}
    Write-StewardJson "$old\filtered.json" @{Schema='cangeq.projects/1';TotalProjects=2;Rows=@()}
    Confirm-Blocked {Invoke-Steward ($opts+@{ProjectsPath="$old\filtered.json"})} 'filtered project report cannot hide a gap'
    $impact=Invoke-Steward $opts
    Confirm-Sample ($impact.Rows.Detail -contains 'ProjectsNotChecked') 'missing project coverage retained'
    Confirm-Sample (@($impact.Rows | Where-Object Status -eq Affected).Count -ge 3) 'whole device includes D and WSL'
    $opts.Scenario='SystemVolume';$opts.Action='export';$opts.OutputPath="$old\base.json"
    $result=Invoke-Steward $opts
    Confirm-Sample ($result.Rows.Status -contains 'SameDiskAtRisk' -and !$result.EraseAuthorized) 'D retained on same physical disk'
    Confirm-Blocked {Invoke-Steward $opts} 'preserve original'
    Copy-Item -LiteralPath $opts.OutputPath -Destination "$new\copy.json"
    [IO.Directory]::Move($old,"$work\unavailable")
    $opts=@{Command='handoff';Action='import';InputPath="$new\copy.json"}
    $result=Invoke-Steward $opts
    Confirm-Sample ($result.Rows.Key -contains 'toolchain' -and $result.Binding -eq 'NotCompared') 'independent import without old system or Git'
    $opts.After=$b
    $result=Invoke-Steward $opts
    Confirm-Sample ($result.Binding -eq 'LocationChangedOrUnknown' -and !$result.AutoAssociated) 'changed path never linked'
    $missing=New-SampleSnapshot
    $missing.Volumes=@($missing.Volumes[1])
    Write-StewardJson "$new\missing.json" $missing
    $opts.After="$new\missing.json"
    Confirm-Sample ((Invoke-Steward $opts).Binding -eq 'MissingOrAmbiguousVolume') 'only D remains'
    $swap=New-SampleSnapshot
    $swap.Volumes[1].VolumeId='new-disk'
    Write-StewardJson "$new\swap.json" $swap
    $opts.After="$new\swap.json"
    Confirm-Sample ((Invoke-Steward $opts).Binding -eq 'IdentityChanged') 'drive letter reuse'
    $tampered=Read-StewardJson $opts.InputPath
    $tampered.Payload=$tampered.Payload.Replace('toolchain','all clear')
    Write-StewardJson "$new\bad.json" $tampered
    Confirm-Blocked {Invoke-Steward @{Command='handoff';Action='import';InputPath="$new\bad.json"}} 'tampered payload'
    $tampered.Schema='unknown'
    Write-StewardJson "$new\unknown.json" $tampered
    Confirm-Blocked {Invoke-Steward @{Command='handoff';Action='import';InputPath="$new\unknown.json"}} 'unknown schema'
    $opts.Action='record'; $opts.After=$b
    foreach ($step in 'T1','T2','T3','T4','T5','T6','T7','Day7','Day30') {
        $opts.OutputPath="$new\$step.json";$opts.Checkpoint=$step
        $receipt=Invoke-Steward $opts
        Confirm-Sample ($receipt.Checkpoints[-1] -eq $step) "resume $step"
        $opts.InputPath=$opts.OutputPath
    }
    $opts.OutputPath="$new\duplicate.json"
    Confirm-Blocked {Invoke-Steward $opts} 'duplicate stage'
    $report=Invoke-Steward @{Command='handoff';Action='report';InputPath=$opts.InputPath;OutputPath="$new\report.json"}
    Confirm-Sample ($report.Comparison.Rows.Count -gt 0 -and $report.Checkpoints.Count -eq 10 -and !$report.EraseAuthorized) 'final report and drift'
    $needs.Gates[1].Status='NA';$needs.Gates[1].Reason=''
    Write-StewardJson "$new\invalid.json" $needs
    Confirm-Blocked {Invoke-Steward @{Command='handoff';Action='impact';Scenario='WholeDisk';Before=$b;InputPath="$new\invalid.json"}} 'NA needs a reason'
    Confirm-Blocked {Write-StewardJson "$new\nested.json" @{} -Outside $work} 'report boundary'
    Confirm-Blocked {Resolve-StewardPath "$new\..\bad.json" -NewFile} 'parent alias'
    Confirm-Blocked {Invoke-Steward @{Command='diff';Before=$b;After=$b;Online=$true}} 'no network opt-in for review'
    Confirm-Blocked {Resolve-StewardPath "$new\reserved.json" -NewFile -Outside '\\server\share'} 'no UNC boundary resolution'
    Confirm-Blocked {Resolve-StewardPath "$new\.git\reserved.json" -NewFile} 'no metadata reports'
    $events="$new\events.jsonl"
    $null=& "$homeDir/whinset.ps1" diff -Before $b -After $b -EventsPath $events -Json
    Confirm-Sample ($LASTEXITCODE -eq 0 -and ![IO.File]::Exists($events)) 'observer ignores session and event sinks'
    "StewardReview assertions=$script:count"
} finally {
    $temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
    if ([IO.Path]::GetDirectoryName($work) -eq $temp -and [IO.Path]::GetFileName($work) -match '^cangeq-review-[0-9a-f]{32}$') {
        Remove-Item -LiteralPath $work -Recurse -Force
    }
}
exit 0
