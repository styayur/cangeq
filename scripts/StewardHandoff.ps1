# Checksum protects the exact UTF-8 payload across PowerShell serializers.
# A digest is not authentication. Imported paths are observations, never file arguments.
function Get-StewardPayloadDigest([string]$Text) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Text))).Replace('-','').ToLowerInvariant() }
    finally { $sha.Dispose() }
}

function Get-StewardGates($Needs) {
    $names = @('独立副本与回读 / independent readback','数据与工程 / data and source','加密与启动 / recovery access',
        '来源与权限 / sources and rights','驱动、网络与身份 / drivers, network, identity','演练与回退 / rehearsal and fallback')
    if ($Needs -and $Needs.Schema -cne 'cangeq.needs/1') { throw 'Unknown requirements schema.' }
    $byId=@{}
    foreach ($gate in $Needs.Gates) {
        if ($gate.Id -cnotmatch '^G[0-5]$' -or $byId.ContainsKey($gate.Id) -or
            $gate.Status -cnotin 'Verified','Failed','NotRun','Confirm','NA' -or
            ($gate.Status -in 'Verified','NA','Failed' -and [string]::IsNullOrWhiteSpace($gate.Reason))) {
            throw 'Each gate needs a unique ID and a supported decision. Document evidence or the reason for NA.'
        }
        $byId[$gate.Id]=$gate
    }
    for ($i=0;$i -lt $names.Count;++$i) {
        $id="G$i"
        $gate=$byId[$id]
        $status=if ($gate) { $gate.Status } elseif ($i -in 2,4) { 'Confirm' } else { 'NotRun' }
        [pscustomobject]@{Kind='Gate';Key=$id;Status=$status;Detail=$names[$i];Evidence=$gate.Reason}
    }
}

function Get-StewardImpact($Sample,[string]$Scenario) {
    if ($Scenario -cnotin 'SystemVolume','WholeDisk') { throw 'Choose SystemVolume or WholeDisk.' }
    $system=@($Sample.Volumes | Where-Object Drive -eq $Sample.SystemDrive)
    if ($system.Count -ne 1 -or !$system[0].DiskId) {
        [pscustomobject]@{Kind='Topology';Key='System';Status='Unknown';Detail='Confirm the physical device and partitions in person';Evidence=$null}
    }
    $mapping=@{}
    foreach ($volume in $Sample.Volumes) {
        $impact='Unknown'
        if ($volume.Drive -eq $Sample.SystemDrive) { $impact='Affected' }
        elseif ($system.Count -eq 1 -and $system[0].DiskId -and $volume.DiskId -and $volume.VolumeId -and
                $volume.Status -eq 'Observed' -and $system[0].Status -eq 'Observed') {
            if ($volume.DiskId -ne $system[0].DiskId) { $impact='OtherDevice' }
            elseif ($Scenario -eq 'WholeDisk') { $impact='Affected' }
            else { $impact='SameDiskAtRisk' }
        }
        $mapping[$volume.Drive]=$impact
        [pscustomobject]@{Kind='Volume';Key=$volume.Drive;Status=$impact;Detail="Partition $($volume.Partition)";Evidence=$volume.DiskId}
    }
    foreach ($row in $Sample.Rows) {
        if ($row.Kind -notin 'Folder','Role','WSL','VirtualDisk','Pointer','Binding') { continue }
        $impact='Unknown'
        if ($row.Status -eq 'Observed' -and $row.Value -match '^([a-z]:)[\\/]') {
            if ($mapping[$Matches[1]]) { $impact=$mapping[$Matches[1]] }
        }
        [pscustomobject]@{Kind=$row.Kind;Key=$row.Key;Status=$impact;Detail=$row.Value;Evidence="$($row.Status) $($row.Reason)"}
    }
}

function Test-StewardBinding($Old,$New) {
    if (!$New) { return 'NotCompared' }
    if (!$Old.Volumes.Count -or $Old.Volumes.Drive -notcontains $Old.SystemDrive -or !$Old.SystemDrive -or $Old.SystemDrive -ne $New.SystemDrive) { return 'Unconfirmed' }
    foreach ($v in $Old.Volumes) {
        $live=@($New.Volumes | Where-Object Drive -eq $v.Drive)
        if ($live.Count -ne 1) { return 'MissingOrAmbiguousVolume' }
        if (!$v.VolumeId -or !$v.DiskId -or $v.Status -ne 'Observed' -or $live[0].Status -ne 'Observed') { return 'Unconfirmed' }
        if ($v.VolumeId -cne $live[0].VolumeId -or $v.DiskId -cne $live[0].DiskId) { return 'IdentityChanged' }
    }
    foreach ($r in $Old.Rows) {
        if ($r.Kind -notin 'Folder','Role','WSL','VirtualDisk','Pointer') { continue }
        $match=@($New.Rows | Where-Object { $_.Kind -eq $r.Kind -and $_.Scope -eq $r.Scope -and $_.Key -eq $r.Key })
        if ($match.Count -ne 1 -or $r.Status -ne 'Observed' -or $match[0].Status -ne 'Observed' -or $r.Value -cne $match[0].Value) {
            return 'LocationChangedOrUnknown'
        }
    }
    return 'Consistent'
}

function Read-StewardHandoff([string]$Path) {
    $envelope=Read-StewardJson $Path
    if ($envelope.Schema -cne 'cangeq.handoff/1' -or $envelope.Payload -isnot [string] -or
        $envelope.Sha256 -cne (Get-StewardPayloadDigest $envelope.Payload) -or $envelope.PSObject.Properties.Name.Count -ne 3) {
        throw 'Invalid handoff or checksum. Keep the original and verify your independent copy.'
    }
    $body=ConvertFrom-StewardJson $envelope.Payload
    if ($body.Schema -cne 'cangeq.checkpoints/1' -or $body.Scenario -cnotin 'SystemVolume','WholeDisk' -or
        $body.Records -isnot [array] -or !$body.Records.Count -or $body.Records[0].Checkpoint -cne 'T0' -or
        $body.Records.Count -gt 10) { throw 'Unsupported checkpoint structure.' }
    $seen=@{}
    $stages='T0','T1','T2','T3','T4','T5','T6','T7','Day7','Day30'
    foreach ($record in $body.Records) {
        if ($record.Checkpoint -cnotmatch '^(T[0-7]|Day7|Day30)$' -or $seen[$record.Checkpoint]) { throw 'Invalid checkpoint.' }
        if ($record.Checkpoint -cne $stages[$seen.Count]) { throw 'Out-of-order checkpoint. Preserve the original and resume from the previous stage.' }
        $seen[$record.Checkpoint]=$true
        Assert-StewardSnapshot $record.Sample
        $null=Get-StewardGates $record.Needs
    }
    $body
}

function Invoke-StewardHandoff([hashtable]$Options) {
    $action=$Options.Action
    $current=$null
    $needs=$null
    $projects=@()
    $projectGaps=@('ProjectsNotChecked')
    if ($action -in 'export','impact') {
        $baseline=Read-StewardJson $Options.Before
        Assert-StewardSnapshot $baseline
        # Companion files in the selected baseline directory only. Never follow embedded paths.
        foreach ($pair in @(@('InputPath','needs.json'),@('ProjectsPath','projects.json'))) {
            if (!$Options[$pair[0]]) {
                $peer=[IO.Path]::Combine([IO.Path]::GetDirectoryName($Options.Before),$pair[1])
                try { $Options[$pair[0]]=Resolve-StewardPath $peer }
                catch { if ($_.Exception.GetBaseException() -isnot [IO.FileNotFoundException]) { throw } }
            }
        }
        if ($Options.InputPath) { $needs=Read-StewardJson $Options.InputPath }
        if ($Options.ProjectsPath) {
            $report=Read-StewardJson $Options.ProjectsPath
            if ($report.Schema -cne 'cangeq.projects/1' -or $report.Rows -isnot [array] -or
                $report.Filter -or $report.Rows.Count -ne $report.TotalProjects) { throw 'Use an unfiltered cangeq.projects/1 report.' }
            $projectGaps=@($report.CoverageGaps)
            if (!$report.Rows.Count) { $projectGaps+='NoTargetsObserved' }
            $projects=@($report.Rows | Select-Object Name,Status,Next,Details)
        }
        $body=[pscustomobject][ordered]@{
            Schema='cangeq.checkpoints/1'; Scenario=$Options.Scenario; Projects=$projects; ProjectGaps=$projectGaps
            Records=@([pscustomobject]@{Checkpoint='T0';Sample=$baseline;Needs=$needs})
        }
    } elseif ($action -in 'import','record','report') {
        $body=Read-StewardHandoff $Options.InputPath
        $baseline=$body.Records[0].Sample
        $latest=$body.Records[-1]
        $needs=$latest.Needs
        if ($Options.After) { $current=Read-StewardJson $Options.After; Assert-StewardSnapshot $current }
        elseif ($body.Records.Count -gt 1) { $current=$latest.Sample }
        if ($action -eq 'record') {
            if (!$Options.After -or $Options.Checkpoint -cnotmatch '^(T[1-7]|Day7|Day30)$' -or
                $Options.Checkpoint -cne @('T0','T1','T2','T3','T4','T5','T6','T7','Day7','Day30')[$body.Records.Count]) { throw 'Supply a fresh checkpoint and snapshot. Existing records are immutable.' }
            if ($Options.ReviewPath) { $needs=Read-StewardJson $Options.ReviewPath }
            $body.Records+=@([pscustomobject]@{Checkpoint=$Options.Checkpoint;Sample=$current;Needs=$needs})
        }
    } else { throw 'Choose impact, export, import, record or report.' }
    $binding=Test-StewardBinding $baseline $current
    $comparison=$null
    if ($current) {
        $comparison=Compare-StewardObservation $baseline $current $null
        if (!$comparison.Comparable -and $binding -eq 'Consistent') { $binding='Incomparable' }
    }
    $rows=@(Get-StewardGates $needs)
    $open=@($rows | Where-Object Status -notin 'Verified','NA').Count
    $rows+=@(Get-StewardImpact $baseline $body.Scenario)
    foreach ($gap in $body.ProjectGaps) {
        $rows+=[pscustomobject]@{Kind='Coverage';Key='Projects';Status='Unknown';Detail=$gap;Evidence='T0'}
    }
    foreach ($source in $baseline.Sources) {
        if ($source.Status -ne 'Observed') {
            $rows+=[pscustomobject]@{Kind='Coverage';Key=$source.Name;Status=$source.Status;Detail=$source.Reason;Evidence='T0'}
        }
    }
    foreach ($p in $body.Projects) {
        $rows+=[pscustomobject]@{Kind='Project';Key=$p.Name;Status=$p.Status;Detail=$p.Next;Evidence=$p.Details}
    }
    foreach ($key in 'Source','PersonalData','Machine') {
        $answer=$needs.Recovery.$key
        $status='Unknown'
        if ($answer.Status -in 'Verified','Failed' -and $answer.Reason) { $status="Declared$($answer.Status)" }
        $rows+=[pscustomobject]@{Kind='Recovery';Key=$key;Status=$status;Detail='Confirm independent readback';Evidence=$answer.Reason}
    }
    foreach ($key in 'Workflows','UniqueData','Pending') {
        foreach ($item in $needs.$key) {
            $rows+=[pscustomobject]@{Kind=$key;Key=$item;Status='Confirm';Detail='Check manually';Evidence=$null}
        }
    }
    if ($current) {
        foreach ($gap in $comparison.Rows) {
            $rows+=[pscustomobject]@{Kind=$gap.Kind;Key=$gap.Key;Status=$gap.Status;Detail=$gap.Impact;Evidence=$gap.Evidence}
        }
    }
    $blockers=[Collections.Generic.List[string]]::new()
    if (!$needs) { $blockers.Add('RequirementsMissing') }
    if ($open) { $blockers.Add('ManualGatesOpen') }
    if ($binding -ne 'Consistent') { $blockers.Add($binding) }
    if (!$baseline.Sources.Count) { $blockers.Add('NoSourceCoverage') }
    foreach ($s in @($baseline,$current)) {
        if (!$s) { continue }
        $age=[datetimeoffset]::UtcNow-[datetimeoffset]$s.EndedUtc
        if ($age.TotalDays -gt 30 -or $age.TotalMinutes -lt -5) { $blockers.Add('ExpiredOrFuture') }
        foreach ($source in $s.Sources) {
            if ($source.Status -ne 'Observed') { $blockers.Add("Coverage/$($source.Name)") }
        }
        if (@($s.Rows|Where-Object Status -in 'Partial','Unknown','Conflict','Denied','Error').Count) { $blockers.Add('ObservationGaps') }
    }
    foreach ($gap in $body.ProjectGaps) { $blockers.Add([string]$gap) }
    if (!$body.Projects.Count -and !$body.ProjectGaps.Count) { $blockers.Add('ProjectsNotChecked') }
    foreach ($p in $body.Projects) {
        $decision=@($needs.Exclusions|Where-Object { $_.Name -ceq $p.Name -and $_.Reason -is [string] -and $_.Reason.Trim() })
        if ($decision.Count -eq 1 -and $p.Status -in 'RemoteRecoverable','Undetermined' -and
            $p.Details -notmatch 'Delta|Branch|Stash|Ignored|Submodule|Lfs|RequiredFile|SharedHistory|CopyUnavailable') {
            $rows+=[pscustomobject]@{Kind='Scope';Key=$p.Name;Status='ExcludedByUser';Detail=$decision[0].Reason;Evidence='Declared'}
            continue
        }
        if ($p.Status -ne 'Completed') { $blockers.Add("Project/$($p.Status)") }
    }
    foreach ($key in 'Source','PersonalData','Machine') {
        $entry=$needs.Recovery.$key
        if ($entry.Status -ne 'Verified' -or !$entry.Reason) { $blockers.Add("Recovery/$key") }
    }
    foreach ($kind in 'UniqueData','Pending','Workflows','ExternalDependencies') { if ($needs.$kind) { $blockers.Add("Confirm/$kind") } }
    foreach ($reason in $comparison.Reasons) { $blockers.Add([string]$reason) }
    if (@($comparison.Rows|Where-Object Status -in 'Conflict','Unknown','Incomparable','Missing','Changed','VersionChanged','SourceChanged','IdentityChanged','PathChanged','ScopeChanged').Count) { $blockers.Add('Drift') }
    # Neither an imported checksum nor a human statement establishes independent recovery.
    $blockers.Add('IndependentReadbackUnverified')
    $reasons=@($blockers | Sort-Object -Unique)
    $summary="人工未决 / Manual $open of 6 · 实测 / Observations $binding · 独立恢复未验证 / Readback unverified · 阻断 / Blockers $($reasons.Count) · $($reasons -join ', ')"
    $response=[pscustomobject][ordered]@{
        Schema='cangeq.readiness/1'; Summary=$summary
        ManualOpen=$open; IndependentRecovery='Unverified'; Blockers=$reasons
        Observations=[ordered]@{Sources=@($baseline.Sources);Comparison=$binding;Latest=$body.Records[-1].Checkpoint}
        Timeline=@($body.Records | ForEach-Object { [ordered]@{Stage=$_.Checkpoint;SampleUtc=$_.Sample.EndedUtc;HasDeclarations=[bool]$_.Needs} })
        Scenario=$body.Scenario; Binding=$binding; AutoAssociated=$false; EraseAuthorized=$false
        Checkpoints=@($body.Records.Checkpoint); Rows=$rows; Comparison=$comparison
    }
    if ($action -in 'export','record') {
        $payload=ConvertTo-Json -InputObject $body -Depth 40 -Compress
        $response | Add-Member NoteProperty OutputEnvelope ([ordered]@{
            Schema='cangeq.handoff/1';Sha256=(Get-StewardPayloadDigest $payload);Payload=$payload
        })
    }
    $response
}
