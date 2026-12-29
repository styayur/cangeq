#requires -Version 5.1
# A standalone review ledger. No agent databases, background work or deletion API.
function Get-StewardDigest($Value) {
    $bytes = [Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $Value -Depth 30 -Compress))
    $sha = [Security.Cryptography.SHA256]::Create()
    try { [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','') } finally { $sha.Dispose() }
}

function Assert-StewardTask($Task) {
    if ($Task.Id -cnotmatch '\A[A-Za-z0-9_-]{1,80}\z' -or $Task.Source -notin 'Git','Codex','Qoder','Manual' -or
        $Task.Retention -notin 'Review','Active','Confirm','Forever' -or !$Task.WorkDirectory -or
        $Task.Projects -isnot [array] -or $Task.Projects.Count -gt 16) {
        throw 'Expected Id, Source, Retention, WorkDirectory and a Projects array.'
    }
    foreach ($field in 'Deliverables','Shared','Open','Activity') {
        if ($Task.$field -isnot [array] -or $Task.$field.Count -gt 64) { throw "Expected array $field (maximum 64)." }
    }
    foreach ($entry in $Task.Projects) {
        if (!$entry.Path -or !$entry.TargetVersion) { throw 'Each task project requires Path and TargetVersion.' }
    }
    foreach ($path in @($Task.WorkDirectory) + @($Task.Shared) + @(Get-StewardProjectRoots $Task.Projects)) {
        if ($path -isnot [string] -or $path -notmatch '\A[A-Z]:[\\/].+' -or $path -match '(^|[\\/])\.{1,2}([\\/]|$)|~[0-9]') {
            throw 'Use absolute long paths on healthy local volumes.'
        }
    }
}

function Get-StewardTaskRoots($Task) {
    $Task.WorkDirectory
    Get-StewardProjectRoots $Task.Projects
    foreach ($path in $Task.Shared) { $path }
}

function Get-StewardTaskSpace([string]$Path) {
    # Observe only file names, sizes and modification times, never session bodies.
    # Metadata is a change signal. Source recovery and outputs have separate checks.
    $root = Resolve-StewardPath $Path -Directory
    $stack = [Collections.Generic.Stack[string]]::new()
    $stack.Push($root)
    $records = [Collections.Generic.List[string]]::new()
    $total = 0L
    while ($stack.Count) {
        foreach ($item in [IO.DirectoryInfo]::new($stack.Pop()).EnumerateFileSystemInfos()) {
            if ($item.Attributes -band 0x441400) { throw 'LinkOrOffline' }
            if ($item.Name -eq '.git') { continue }
            if ($records.Count -ge 50000) { throw 'ScopeLimit' }
            if ($item -is [IO.DirectoryInfo]) {
                if ($item.Name -in 'sessions','archived_sessions') { throw 'SessionExcluded' }
                $stack.Push($item.FullName)
                $records.Add($item.FullName)
            } else {
                $total += $item.Length
                $records.Add("$($item.FullName)|$($item.Length)|$($item.LastWriteTimeUtc.Ticks)")
            }
        }
    }
    $records.Sort([StringComparer]::Ordinal)
    [pscustomobject]@{LogicalBytes=$total;Entries=$records.Count;MetadataDigest=Get-StewardDigest $records.ToArray()}
}

function Get-StewardDeliveries($Task,$Roots,$Gaps) {
    if (!$Task.Deliverables.Count -and [string]::IsNullOrWhiteSpace($Task.NoUniqueOutputs)) { $Gaps.Add('ConfirmUniqueOutputs') }
    $budget = 128MB
    foreach ($asset in $Task.Deliverables) {
        if ($asset.ExcludedReason -is [string] -and $asset.ExcludedReason.Trim()) {
            [pscustomobject]@{Path=$asset.Path;Disposition='UserExcluded';Reason=$asset.ExcludedReason}
            continue
        }
        try {
            $file = Resolve-StewardPath $asset.Path
            $copy = Resolve-StewardPath $asset.DeliveredTo -Outside $Roots
            if ($file -eq $copy) { throw 'SameFile' }
            . (Join-Path $PSScriptRoot 'StewardStorage.ps1')
            Initialize-StewardScan
            if (![Cangeq.CapacityScan]::HasSingleLink($file) -or ![Cangeq.CapacityScan]::HasSingleLink($copy)) { throw 'DeliveryNotDistinct' }
            $budget -= [IO.FileInfo]::new($file).Length + [IO.FileInfo]::new($copy).Length
            if ($budget -lt 0) { throw 'DeliverySizeLimit' }
            $hash = (Get-FileHash -LiteralPath $file -Algorithm SHA256 -ErrorAction Stop).Hash
            if (!$hash -or (Get-FileHash -LiteralPath $copy -Algorithm SHA256 -ErrorAction Stop).Hash -cne $hash) { throw 'DigestMismatch' }
            [pscustomobject]@{Path=$file;DeliveredTo=$copy;Disposition='ContentMatched';Sha256=$hash}
        } catch {
            $Gaps.Add('DeliveryUnverified')
            [pscustomobject]@{Path=$asset.Path;Disposition='Review'}
        }
    }
}

function Get-StewardTaskReview($Record,$Roots,$Budget,[bool]$Online) {
    $task = $Record.Task
    $gaps = [Collections.Generic.List[string]]::new()
    if ($task.OwnershipConfirmed -isnot [bool] -or !$task.OwnershipConfirmed) { $gaps.Add('OwnerUnconfirmed') }
    if ($task.Retention -ne 'Review') { $gaps.Add('Retention' + $task.Retention) }
    if ($task.Open.Count) { $gaps.Add('UnresolvedDependencies') }
    foreach ($dependency in $task.Shared) {
        try { $null = Resolve-StewardPath $dependency -Directory } catch { $gaps.Add('SharedUnavailable') }
    }
    $space = $null
    try { $space = Get-StewardTaskSpace $task.WorkDirectory } catch { $gaps.Add('WorkspaceIncomplete') }
    $outputs = @(Get-StewardDeliveries $task $Roots $gaps)
    $targets = @(Get-StewardBatch $task.Projects $Budget $Online $false)
    if (!$targets.Count) { $gaps.Add('ProjectUnknown') }
    $pending = $false
    $proof = @(
        foreach ($target in $targets) {
            $ev = $target.Evidence
            if ($target.Status -eq 'PendingDelta') { $pending = $true; $gaps.Add('PendingDelta') }
            if (!$ev.TargetCommit -or @($target.Issues | Where-Object { $_ -ne 'RemoteNotVerified' }).Count) { $gaps.Add('SourceIncomplete') }
            if ($Online -and $ev.Remote -ne 'ArchiveVerified') { $gaps.Add('ArchiveRequired') }
            [ordered]@{Head=$ev.HeadCommit;Target=$ev.TargetCommit;Detached=$ev.Detached;Branches=$ev.Branches;History=$target.History}
        }
    )
    $fingerprint = Get-StewardDigest ([ordered]@{Task=$task;Targets=$proof;Outputs=$outputs;Space=$space})
    $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    if ($Record.Stage -ne 'Active' -and $Record.Fingerprint -cne $fingerprint) { $gaps.Add('EvidenceChanged') }
    if ($Record.Stage -in 'Verified','Retired','Reclaimable') {
        $age = $now - [long]$Record.VerifiedAt
        if (!$Record.VerifiedAt -or $age -lt 0 -or $age -gt 604800) { $gaps.Add('VerificationExpired') }
    }
    $effective = if ($gaps.Count) { 'Active' } else { $Record.Stage }
    $next = switch ($effective) {
        Active { 'Delivered' }
        Delivered { 'Verified' }
        Verified { 'Retired' }
        Retired { 'Reclaimable' }
        Reclaimable { 'ReviewOnly' }
    }
    $inferred = switch -Regex ($task.WorkDirectory) {
        '[\\/]\.?codex[\\/]' { 'Codex'; break }
        '[\\/]\.?qoder[\\/]' { 'Qoder'; break }
        default { if (@($targets | Where-Object History).Count) { 'Git' } else { 'Unknown' } }
    }
    [pscustomobject]@{
        Name=$task.Id;Status=$effective;Next=$next;Details=($gaps -join ', ');RecordedStage=$Record.Stage
        Pending=$pending;Source=$task.Source;InferredSource=$inferred;WorkDirectory=$task.WorkDirectory;OwnershipConfirmed=$task.OwnershipConfirmed
        Retention=$task.Retention;Activity=$task.Activity;Open=$task.Open;Deliverables=$outputs;Shared=$task.Shared
        Space=$space;Targets=$targets;VerifiedAt=$Record.VerifiedAt;Fingerprint=$fingerprint
        AffectedTasks=@();BlockedBy=@();CanExclude=$false;Recommendation='Keep'
    }
}

function Test-StewardShared($One,$Other) {
    foreach ($path in (Get-StewardTaskRoots $One)) {
        $a = [IO.Path]::GetFullPath($path).TrimEnd('\') + '\'
        foreach ($peer in (Get-StewardTaskRoots $Other)) {
            $b = [IO.Path]::GetFullPath($peer).TrimEnd('\') + '\'
            if ($a.StartsWith($b,[StringComparison]::OrdinalIgnoreCase) -or $b.StartsWith($a,[StringComparison]::OrdinalIgnoreCase)) { return $true }
        }
    }
    $false
}

function Save-StewardTaskLedger($File,$Ledger,$Expected,$Roots) {
    # Exclusive create plus version comparison serializes writers using this protocol.
    # An interrupted write leaves the previous ledger in place. Never replace a report.
    $folder = [IO.Path]::GetDirectoryName($File)
    $temporary = [IO.Path]::Combine($folder,"task-$([guid]::NewGuid().ToString('N')).json")
    $lease = [IO.File]::Open("$File.lock",'CreateNew','Write','None')
    try {
        if ($Expected) {
            $null = Resolve-StewardPath $File -Outside $Roots
            if ((Get-FileHash -LiteralPath $File -Algorithm SHA256).Hash -cne $Expected) { throw 'Task state conflict. Reload before retrying.' }
        }
        $Ledger.Revision++
        Write-StewardJson $temporary $Ledger -Outside $Roots
        if ($Expected) { [IO.File]::Replace($temporary,$File,[NullString]::Value) }
        else { [IO.File]::Move($temporary,$File) }
    } finally {
        $lease.Dispose()
        [IO.File]::Delete("$File.lock")
    }
}

function Invoke-StewardTasks([hashtable]$Options) {
    Set-StrictMode -Off
    $action = $Options.Action
    if (!$action) { $action='list' }
    if ($action -notin 'register','list','preview','advance') { throw 'Expected tasks register, list, preview or advance.' }
    if ($Options.Online -and $action -ne 'advance') { throw 'Only tasks advance supports online verification.' }
    if ($action -in 'preview','advance' -and !$Options.Id) { throw 'Choose a task Id.' }
    $file = [string]$Options.StatePath
    Assert-CangeqAccess $file
    if ($file -notmatch '\A[A-Z]:[\\/].+\.json\z' -or $file -match '[\\/]\.git[\\/]') { throw 'Choose an independent local JSON ledger.' }
    $expected = $null
    try {
        $file = Resolve-StewardPath $file
        $expected = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash
    } catch {
        if ($action -ne 'register') { throw }
        $file = Resolve-StewardPath $file -NewFile
    }
    $byId = @{}
    if ($expected) {
        $ledger = Read-StewardJson $file
        if ($ledger.Kind -cne 'cangeq.tasks' -or $ledger.SchemaVersion -ne 1 -or $ledger.Tasks -isnot [array] -or
            $ledger.Tasks.Count -notin (1..64) -or [long]$ledger.Revision -lt 1) { throw 'Unsupported task ledger.' }
        foreach ($record in $ledger.Tasks) {
            Assert-StewardTask $record.Task
            if ($record.Stage -notin 'Active','Delivered','Verified','Retired','Reclaimable' -or $byId.ContainsKey($record.Task.Id)) { throw 'Invalid stage or duplicate task.' }
            $byId[$record.Task.Id] = $record
        }
    } else {
        $ledger = [pscustomobject]@{Kind='cangeq.tasks';SchemaVersion=1;Revision=0;Tasks=@()}
    }
    $id = $Options.Id
    $changed = $false
    if ($action -eq 'register') {
        $task = Read-StewardJson $Options.InputPath
        if ($task.SchemaVersion -ne 1) { throw 'Expected task schema 1.' }
        Assert-StewardTask $task
        $id = $task.Id
        $prior = $byId[$id]
        if (!$prior -or (Get-StewardDigest $prior.Task) -cne (Get-StewardDigest $task)) {
            if ($prior -and $task.ExpectedRevision -ne $ledger.Revision) { throw 'Task already exists. Set ExpectedRevision to explicitly revise it.' }
            if (!$prior -and $ledger.Tasks.Count -ge 64) { throw 'Task ledger limit reached.' }
            $byId[$id] = [pscustomobject]@{Task=$task;Stage='Active';Fingerprint=$null;VerifiedAt=$null}
            $ledger.Tasks = @($byId.Values | Sort-Object { $_.Task.Id })
            $changed = $true
        }
    }
    if ($id -and !$byId.ContainsKey($id)) { throw 'Unknown task Id.' }
    $roots = @($ledger.Tasks | ForEach-Object { Get-StewardTaskRoots $_.Task })
    if ($expected) { $null = Resolve-StewardPath $file -Outside $roots }
    else { $null = Resolve-StewardPath $file -NewFile -Outside $roots }
    $budget = New-StewardRequestBudget
    $budget.Excluded = $roots
    $reviews = @{}
    foreach ($record in $ledger.Tasks) {
        $key = $record.Task.Id
        $network = $Options.Online -and $key -eq $id -and $record.Stage -ne 'Active'
        $reviews[$key] = Get-StewardTaskReview $record $roots $budget $network
    }
    $rows = @(
        foreach ($record in $ledger.Tasks) {
            $key = $record.Task.Id
            $row = $reviews[$key]
            foreach ($peer in $ledger.Tasks) {
                $other = $peer.Task.Id
                if ($other -eq $key -or !(Test-StewardShared $record.Task $peer.Task)) { continue }
                $row.AffectedTasks += $other
                if ($reviews[$other].Status -notin 'Retired','Reclaimable') { $row.BlockedBy += $other }
            }
            if ($row.BlockedBy.Count) {
                if ($row.Status -eq 'Reclaimable') { $row.Status = 'Retired'; $row.Next = 'Reclaimable' }
                if ($row.Status -eq 'Retired') { $row.Details = 'SharedInUse' }
            }
            if ($action -eq 'advance' -and $key -eq $id) {
                # Only an explicit state operation can persist revocation. A failed
                # refresh must not resurrect a stale exclusion at the next offline read.
                if ($row.Status -eq 'Active' -and $record.Stage -in 'Verified','Retired','Reclaimable') {
                    $record.Stage = $row.RecordedStage = 'Active'
                    $record.Fingerprint = $null
                    $record.VerifiedAt = $row.VerifiedAt = $null
                    $changed = $true
                }
                if (!$row.Details -and $row.Next -in 'Verified','Reclaimable' -and !$Options.Online) { $row.Details = 'ExplicitOnlineVerificationRequired' }
                if (!$row.Details -and $row.Next -ne 'ReviewOnly') {
                    $record.Stage = $row.Status = $row.Next
                    $record.Fingerprint = $row.Fingerprint
                    if ($row.Status -in 'Verified','Reclaimable') {
                        $record.VerifiedAt = $row.VerifiedAt = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
                    }
                    $row.RecordedStage = $record.Stage
                    $row.Next = @{Delivered='Verified';Verified='Retired';Retired='Reclaimable';Reclaimable='ReviewOnly'}[$record.Stage]
                    $changed = $true
                }
            }
            $row.CanExclude = $row.Status -in 'Retired','Reclaimable' -and !$row.BlockedBy.Count
            if ($row.CanExclude) { $row.Recommendation = 'ExcludeFromMigration' }
            if ($row.Status -eq 'Reclaimable') { $row.Recommendation = 'ReviewOnly' }
            if ($id -and $id -ne $key) { continue }
            if ($Options.Filter -eq 'Pending' -and !$row.Pending) { continue }
            if ($Options.Filter -eq 'Excluded' -and !$row.CanExclude) { continue }
            $row
        }
    )
    if ($changed) { Save-StewardTaskLedger $file $ledger $expected $roots }
    [pscustomobject]@{
        Schema='cangeq.tasks-review/1';Rows=$rows;Revision=$ledger.Revision;Changed=$changed;TotalTasks=$ledger.Tasks.Count;OutsideRoots=$roots
        Summary="任务 / Tasks $($ledger.Tasks.Count) · 修订 / Revision $($ledger.Revision) · 仅建议，不删除 / Advisory only"
    }
}
