# Data-only comparisons. No paths in a snapshot or a policy are opened.
function Assert-StewardSnapshot($Sample) {
    if ($Sample.Schema -cne 'cangeq.inspect/1' -or !$Sample.Privilege -or !$Sample.Scope -or
        $Sample.Rows -isnot [array] -or !$Sample.EndedUtc -or $Sample.Share -or $Sample.Redacted) {
        throw 'A private cangeq.inspect/1 snapshot is required.'
    }
    $null = [datetimeoffset]$Sample.EndedUtc
    if ($Sample.Rows.Count -gt 50000) { throw 'Snapshot row limit exceeded.' }
}

function Get-StewardSlot($Row) {
    # Keep identity segments separate even if a display name contains delimiters.
    if (!$Row.Kind -or [string]::IsNullOrWhiteSpace([string]$Row.Key)) { throw 'Missing observation identity.' }
    ConvertTo-Json -InputObject @([string]$Row.Kind,[string]$Row.Scope,[string]$Row.Key) -Compress
}

function Get-StewardVersion([string]$Value) {
    if ($Value -match '^\d+(\.\d+)*$') { return $Value -replace '(\.0)+$','' }
    return $Value
}

function Compare-StewardObservation {
    param($Earlier,$Later,$Policy)
    Assert-StewardSnapshot $Later
    $reasons = [Collections.Generic.List[string]]::new()
    $left = @{}
    $right = @{}
    $duplicates = @{}
    $layers = @{}
    $overrides = [Collections.Generic.List[object]]::new()
    $exceptions = @{}
    $age = 30
    if ($Policy) {
        if ($Policy.Schema -cne 'cangeq.policy/1') { throw 'Unknown policy schema.' }
        if ($null -ne $Policy.MaxAgeDays) {
            $age = [int]$Policy.MaxAgeDays
            if ($age -lt 1 -or $age -gt 365) { throw 'Invalid policy age.' }
        }
        foreach ($exception in $Policy.Exceptions) {
            if (!$exception.Scope -or !$exception.Reason -or !$exception.UntilUtc -or !$exception.Source -or
                $null -eq $exception.Value) { throw 'Exceptions require scope, source, value, reason and expiration.' }
            $null = [datetimeoffset]$exception.UntilUtc
            $slot = Get-StewardSlot $exception
            if ($exceptions.ContainsKey($slot)) { throw 'Ambiguous exceptions.' }
            $exceptions[$slot]=$exception
        }
    }
    $asOf = [datetimeoffset]::UtcNow
    $at = [datetimeoffset]$Later.EndedUtc
    if ($at -lt $asOf.AddDays(-$age) -or $at -gt $asOf.AddMinutes(5)) { $reasons.Add('ExpiredOrFuture') }
    if ($Earlier) {
        Assert-StewardSnapshot $Earlier
        $start = [datetimeoffset]$Earlier.EndedUtc
        if ($start -lt $asOf.AddDays(-$age) -or $start -gt $at) { $reasons.Add('BaselineTime') }
        if ($Earlier.Privilege -ne $Later.Privilege) { $reasons.Add('Privilege') }
        if ($Earlier.Scope -ne $Later.Scope -or
            ($Earlier.Exclusions -join '|') -ne ($Later.Exclusions -join '|')) { $reasons.Add('Scope') }
        foreach ($row in $Earlier.Rows) {
            $slot = Get-StewardSlot $row
            if ($left.ContainsKey($slot)) { $duplicates[$slot]=$true }
            $left[$slot]=$row
        }
    } else {
        if (!$Policy) { throw 'Choose an approved policy.' }
        foreach ($layer in 'Public','Scenario','Private','Device') {
            foreach ($item in $Policy.$layer) {
                if (!$item.Scope -or !$item.Source -or $null -eq $item.Value -or
                    ($item.VersionPolicy -and $item.VersionPolicy -notin 'Exact','AutoUpdate','Minimum')) { throw 'Invalid expected row.' }
                $slot = Get-StewardSlot $item
                if ($left.ContainsKey($slot)) {
                    if ($layers[$slot] -eq $layer) { throw 'Duplicate expectation in one layer.' }
                    $overrides.Add([pscustomobject]@{Key=$item.Key;Previous=$layers[$slot];Winner=$layer;From=$left[$slot].Value;To=$item.Value})
                }
                $left[$slot]=$item
                $layers[$slot]=$layer
            }
        }
        if (!$left.Count) { throw 'No approved expectations.' }
        if ($Policy.Privilege -and $Later.Privilege -ne $Policy.Privilege) { $reasons.Add('Privilege') }
        if ($Policy.Scope -and $Later.Scope -ne $Policy.Scope) { $reasons.Add('Scope') }
    }
    foreach ($row in $Later.Rows) {
        $slot = Get-StewardSlot $row
        if ($right.ContainsKey($slot)) { $duplicates[$slot]=$true }
        $right[$slot]=$row
    }
    $keys = @($left.Keys)
    if ($Earlier) { $keys += @($right.Keys) }
    $results = [Collections.Generic.List[object]]::new()
    foreach ($slot in ($keys | Sort-Object -Unique)) {
        $a=$left[$slot]
        $b=$right[$slot]
        $row = if ($b) { $b } else { $a }
        $state = 'Changed'
        $impact = 'Baseline differs'
        $next = 'Review evidence and confirm the intended value'
        $old=[string]$a.Value
        $new=[string]$b.Value
        if ($duplicates[$slot]) {
            $state='Conflict'; $impact='Several registrations share this identity'; $next='Compare all sources before deciding'
        } elseif (!$b -or ($b.Status -and $b.Status -notin 'Observed','Missing') -or
                ($a.Status -and $a.Status -notin 'Observed','Missing')) {
            $state='Unknown'; $impact='Evidence missing or partial'; $next='Repeat in the same context'
        } elseif (!$a) { $state='Added' }
        elseif ($b.Status -eq 'Missing' -and $a.Status -ne 'Missing') { $state='Missing'; $impact='Required value unavailable' }
        elseif ($a.Source -ne $b.Source) { $state='SourceChanged'; $impact='Verify identity and publisher' }
        elseif ($row.Kind -eq 'Software' -and ($Earlier -or $a.PackageId) -and $a.PackageId -ne $b.PackageId) {
            $state='IdentityChanged'; $impact='Registered package identity differs'; $next='Confirm source and package ID'
        }
        elseif ($row.Kind -eq 'Software') {
            if ($old -ceq $new) { continue }
            if ((Get-StewardVersion $old) -ceq (Get-StewardVersion $new)) { $state='Equivalent'; $impact='Trailing zeros only'; $next='No change needed' }
            elseif ($a.VersionPolicy -in 'AutoUpdate','Minimum' -and ($new -as [version]) -and ($old -as [version]) -and $new -match '^\d+(\.\d+){1,3}$' -and
                $old -match '^\d+(\.\d+){1,3}$' -and [version]$new -gt [version]$old) {
                $state='WithinPolicy'; $impact='Newer version allowed'; $next='Confirm application health'
            } else { $state='VersionChanged'; $impact='Review version requirements' }
        } elseif ($old -ceq $new -and (!$a.Status -or $a.Status -eq $b.Status)) { continue }
        if ($row.Kind -eq 'Path' -and $row.Scope -ne 'Process' -and $new -match '(?i)(^|[\\/])(temp|tmp)([\\/]|$)|%te?mp%') {
            $impact='Temporary directory in persistent PATH'; $next='Check PATH order in a new terminal'
        } elseif ($row.Kind -in 'Resolution','Manager' -and $row.Scope -eq 'Process') { $impact='Process environment may be injected' }
        elseif ($row.Kind -eq 'Volume') { $impact='Drive letter may have been reused'; $next='Verify physical and volume identities' }
        elseif ($row.Kind -in 'Role','Folder','Pointer','WSL') { $impact='Workflows may refer to the old location' }
        elseif ($row.Kind -in 'Startup','Task') { $impact='Check ownership and startup source' }
        $exception = $exceptions[$slot]
        $decision = $null
        if ($exception -and $b -and $exception.Source -ceq $b.Source -and $exception.Value -ceq $new) {
            $decision = 'Expired'
            if ([datetimeoffset]$exception.UntilUtc -gt $asOf) {
                $decision='OutOfScope'
                if ($state -notin 'Unknown','Conflict','Missing') { $state='Excepted'; $decision=$exception.Reason }
            }
        }
        if ($reasons.Count) { $state='Incomparable'; $next='Recollect comparable observations' }
        $results.Add([pscustomobject][ordered]@{
            Kind=$row.Kind; Key=$row.Key; Scope=$row.Scope; Status=$state; Before=$a.Value; After=$b.Value
            Evidence="$($a.Source) -> $($b.Source) [$($b.Status)]"; Impact=$impact; Next=$next
            BeforeIdentity=$a.PackageId; AfterIdentity=$b.PackageId
            Layer=$layers[$slot]; Exception=$decision
        })
    }
    $count = $results.Count
    $summary = if ($reasons.Count) { "不可比 / Incomparable · $($reasons -join ', ')" } else { "差异与未决项 / Differences and gaps · $count" }
    [pscustomobject][ordered]@{
        Schema='cangeq.review/1'; Summary=$summary; Comparable=($reasons.Count -eq 0); Reasons=$reasons.ToArray()
        Overrides=$overrides.ToArray(); Rows=$results.ToArray(); ReviewOnly=$true
    }
}

function Invoke-StewardReview([hashtable]$Options) {
    $policy=$null
    $baseline=$null
    if ($Options.InputPath) { $policy=Read-StewardJson $Options.InputPath }
    if ($Options.Command -eq 'diff') {
        if (!$Options.Before -or !$Options.After) { throw 'diff requires both snapshots.' }
        $baseline=Read-StewardJson $Options.Before
    } elseif ($Options.Action -ne 'plan' -or !$policy) { throw 'Use reconcile plan with an approved policy.' }
    if ($Options.After) { $current=Read-StewardJson $Options.After }
    else {
        . (Join-Path $PSScriptRoot 'StewardInspect.ps1')
        $current=Invoke-StewardInspect @{Action='all'}
    }
    $review=Compare-StewardObservation $baseline $current $policy
    $review | Add-Member NoteProperty OutsideRoots $current.OutsideRoots
    $review
}
