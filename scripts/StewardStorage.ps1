function Initialize-StewardScan {
    if (!('Cangeq.CapacityScan' -as [type])) {
        Add-Type -TypeDefinition ([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'StewardScan.cs'))) -ErrorAction Stop
    }
}

function Get-StewardScanLimit($Options,$Name,$Default,$Min,$Max) {
    if (!$Options.ContainsKey($Name)) { return $Default }
    $v=[int]$Options[$Name]
    if ($v -lt $Min -or $v -gt $Max) {throw "Invalid $Name. Use $Min to $Max."}
    $v
}

function Invoke-StewardScan([hashtable]$Options) {
    $depth=Get-StewardScanLimit $Options MaxDepth 12 0 64
    $entries=Get-StewardScanLimit $Options MaxEntries 100000 1 5000000
    $seconds=Get-StewardScanLimit $Options MaxSeconds 60 1 1800
    if ([bool]$Options.Root -eq [bool]$Options.InputPath) {throw 'Choose -Root or -InputPath.'}
    $spec=if ($Options.Root) {[pscustomobject]@{Roots=@($Options.Root);Tasks=@()}} else {Read-StewardJson $Options.InputPath}
    if ($spec.Roots -isnot [array] -or $spec.Roots.Count -lt 1 -or $spec.Roots.Count -gt 64 -or
        @($spec.Tasks).Count -gt 128) {throw 'Use 1-64 roots and at most 128 task associations.'}
    $gaps=@();$roots=@();$tasks=@{}
    foreach ($path in @($spec.Roots | Sort-Object Length)) {
        if ($path -isnot [string] -or $path -notmatch '^[A-DF-Z]:[\\/].+') {throw 'Use healthy local directories only.'}
        if ($path -match '[\\/](?:sessions|archived_sessions)(?:[\\/]|$)') {throw 'Session directories are excluded.'}
        try {$normal=Resolve-StewardPath $path -Directory}
        catch {
            $failure=$_.Exception.GetBaseException()
            if ($failure -is [UnauthorizedAccessException]) {$gaps+="Denied | $path"}
            elseif ($failure -is [IO.DirectoryNotFoundException] -or $failure -is [IO.FileNotFoundException]) {$gaps+="Missing | $path"}
            elseif ($failure.Message -eq 'Volume unavailable.') {$gaps+="Offline | $path"}
            else {throw}
            continue
        }
        $overlap=$false
        foreach ($r in $roots) {
            if (($normal+'\').StartsWith($r+'\',[StringComparison]::OrdinalIgnoreCase)) {$overlap=$true;break}
        }
        if (!$overlap) {$roots+=$normal}
    }
    $roots=@($roots|Sort-Object)
    foreach ($task in $spec.Tasks) {
        if ($task.Id -isnot [string] -or $task.Id -notmatch '^[\w.-]{1,96}$' -or $task.Path -notmatch '^[A-DF-Z]:[\\/].+') {
            throw 'Use a task ID and an absolute directory within the selected roots.'
        }
        $folder=[IO.Path]::GetFullPath($task.Path).TrimEnd('\')
        if ($tasks.ContainsKey($folder) -or !@($roots | Where-Object {($folder+'\').StartsWith($_+'\',[StringComparison]::OrdinalIgnoreCase)}).Count) {
            throw 'Task path duplicated or outside roots.'
        }
        $tasks[$folder]=$task.Id
    }
    $cancel=$null
    if ($Options.CancelPath) {$cancel=Resolve-StewardPath $Options.CancelPath -NewFile -Outside $roots}
    Initialize-StewardScan
    $start=[datetime]::UtcNow.ToString('o')
    $scan=[Cangeq.CapacityScan]::new()
    $scan.Run([string[]]$roots,$tasks,$depth,$entries,$seconds,$cancel,$Options.Progress)
    $rows=@($scan.Rows | ForEach-Object {
        if (!$_.Files -and $_.Status -eq 'Partial') {
            [pscustomobject]@{
                Path=$_.Path; Category=$_.Category; Task=$_.Task; Status='Partial'; Files=$null
                LogicalBytes=$null; AllocatedBytes=$null; SingleLinkBytes=$null
                SharedLinks=$_.SharedLinks; SparseOrCompressed=$_.SparseOrCompressed
            }
        } else {$_}
    } | Sort-Object @{Expression='AllocatedBytes';Descending=$true},Path,Category,Task)
    $gaps+=@($scan.Gaps)
    $status=if ($scan.StopReason -or $gaps.Count) {'Partial'} else {'Observed'}
    $logical=$allocated=$null
    if (@($rows | Where-Object Files).Count -or $status -eq 'Observed') {
        $logical=0L;$allocated=0L
        foreach ($row in $rows) {
            if ($null -eq $row.LogicalBytes) {continue}
            $logical+=$row.LogicalBytes
            $allocated+=$row.AllocatedBytes
            if ($status -eq 'Partial') {$row.Status='Partial'}
        }
    }
    $taskUsage=@($rows | Where-Object Task | Group-Object Task | ForEach-Object {
        $bytes=if (@($_.Group | Where-Object { $null -ne $_.AllocatedBytes }).Count) {
            [long]($_.Group | Measure-Object AllocatedBytes -Sum).Sum
        }
        [pscustomobject]@{
            Task=$_.Name; ObservedBytes=$bytes
            Suggestion='Review outputs and every dependent task. No removal authorized.'
        }
    } | Sort-Object ObservedBytes -Descending)
    $volumes=@(foreach ($root in $roots) {$root.Substring(0,3)} )
    $free=@(foreach ($volume in @($volumes | Sort-Object -Unique)) {
        try {[pscustomobject]@{Drive=$volume;AvailableBytes=[IO.DriveInfo]::new($volume).AvailableFreeSpace;Status='Observed'}}
        catch {[pscustomobject]@{Drive=$volume;AvailableBytes=$null;Status='Error'}}
    })
    $ids=@($scan.VolumeIds)
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
    try {
        $admin=[Security.Principal.WindowsPrincipal]::new($identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } finally {$identity.Dispose()}
    $privilege=if ($admin) {'Administrator'} else {'Standard'}
    [pscustomobject][ordered]@{
        Schema='cangeq.capacity/1'; StartedUtc=$start; EndedUtc=[datetime]::UtcNow.ToString('o')
        Status=$status; Privilege=$privilege; Roots=$roots; OutsideRoots=$roots; VolumeIds=$ids; VolumeSpace=$free
        MaxDepth=$depth; MaxEntries=$entries; MaxSeconds=$seconds; Workers=1; Units='bytes'
        Entries=$scan.Entries; ElapsedMs=$scan.ElapsedMs; StopReason=$scan.StopReason
        LastDirectory=$scan.LastDirectory; Skipped=$scan.Skipped+($gaps.Count-$scan.Gaps.Count); Gaps=$gaps
        LogicalBytes=$logical; AllocatedBytes=$allocated; EstimatedReclaimableBytes=$null
        SharedLinks=$scan.SharedLinks; Rows=$rows; TaskUsage=$taskUsage
        Summary="$status $($scan.StopReason) ($($scan.Entries) entries). Observed logical $logical B, allocated $allocated B. Review largest paths first. Reclaimable unknown."
    }
}

function Compare-StewardCapacity($Before,$After) {
    foreach ($sample in $Before,$After) {
        if ($sample.Schema -cne 'cangeq.capacity/1') {throw 'Use two capacity scans.'}
    }
    $comparable=$true
    foreach ($sample in $Before,$After) {
        if (!$sample.StartedUtc -or !$sample.EndedUtc -or ([datetimeoffset]$sample.StartedUtc) -gt ([datetimeoffset]$sample.EndedUtc) -or
            $sample.Status -ne 'Observed' -or !$sample.VolumeIds.Count -or $sample.VolumeIds.Count -ne $sample.Roots.Count -or
            $null -eq $sample.LogicalBytes -or $null -eq $sample.AllocatedBytes -or $sample.Units -ne 'bytes') {$comparable=$false}
    }
    if (($Before.Roots -join '|') -ine ($After.Roots -join '|') -or ($Before.VolumeIds -join '|') -ine ($After.VolumeIds -join '|') -or
        !$Before.Privilege -or $Before.Privilege -ne $After.Privilege -or $Before.MaxDepth -ne $After.MaxDepth -or ([datetimeoffset]$Before.EndedUtc) -gt ([datetimeoffset]$After.StartedUtc)) {$comparable=$false}
    $status=if ($comparable) {'Comparable'} else {'Incomparable'}
    $rows=@(foreach ($key in 'LogicalBytes','AllocatedBytes') {
        $delta=if ($comparable) {[long]$After.$key-[long]$Before.$key}
        [pscustomobject]@{Measure=$key;Before=$Before.$key;After=$After.$key;Delta=$delta;Status=$status}
    })
    [pscustomobject]@{Schema='cangeq.capacity-diff/1';Status=$status;Rows=$rows;Summary="$status. Compare complete scans on identical roots, volumes and depth, oldest first."}
}

function Measure-StewardBudget($Spec) {
    # Concurrent destination peak, with mutually distinct inputs. Don't count existing source allocations twice.
    $peak=0L
    $rows=@(foreach ($name in 'DataBytes','DownloadBytes','UnpackBytes','ParallelBuildBytes','RollbackBytes','ReserveBytes','AvailableBytes') {
        $amount=$Spec.$name
        if ($name -eq 'AvailableBytes' -and $null -eq $amount) {continue}
        if (($amount -isnot [int] -and $amount -isnot [long]) -or $amount -lt 0 -or $amount -gt 1PB) {throw "Use a non-negative integer up to 1 PiB for $name."}
        if ($name -ne 'AvailableBytes') {$peak+=$amount}
        [pscustomobject]@{Component=$name;Bytes=$amount}
    })
    $margin=if ($null -ne $Spec.AvailableBytes) {$Spec.AvailableBytes-$peak}
    $status=if ($null -eq $margin) {'Unknown'} elseif ($margin -lt 0) {'Shortfall'} else {'WithinBudget'}
    [pscustomobject]@{
        Schema='cangeq.budget/1'; Status=$status; PeakBytes=$peak; MarginBytes=$margin; Rows=$rows
        Summary="$status. Destination peak including reserve $peak B. No space reclamation assumed."
    }
}

function Invoke-StewardStorage([hashtable]$Options) {
    switch ($Options.Action) {
        scan {Invoke-StewardScan $Options}
        compare {Compare-StewardCapacity (Read-StewardJson $Options.Before) (Read-StewardJson $Options.After)}
        budget {Measure-StewardBudget (Read-StewardJson $Options.InputPath)}
        default {throw 'Choose scan, compare or budget.'}
    }
}
