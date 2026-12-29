#requires -Version 5.1
. (Join-Path $PSScriptRoot 'Steward.Common.ps1')

function Get-StewardHelp {
    @"
Stewardship / 只读观察与交接 · docs/stewardship.md
  workstation capture -OutputPath <full-path-to-profile.json>
  workstation preview -InputPath <full-path-to-profile.json> [-ExpectedReviewHash digest]
  workstation refresh -InputPath <full-path-to-profile.json> -OutputPath <new-full-path.json>
  inspect [all|storage|software|runtimes|startup|workspace] [-Share]
  capacity scan -Root <dir> [-MaxDepth n -MaxEntries n -MaxSeconds n -CancelPath file]
  capacity budget -InputPath budget.json | capacity compare -Before a.json -After b.json
  projects discover|inspect|verify|recovery-plan -Root <dir> | -InputPath projects.json [-Before previous.json]
  tasks register -StatePath tasks.json -InputPath task.json
  tasks list|preview|advance -StatePath tasks.json [-Id name] [-Filter Pending|Excluded]
  snapshot -OutputPath baseline.json
  diff -Before a.json -After b.json [-InputPath policy.json]
  reconcile plan -InputPath policy.json [-After b.json]
  handoff impact|export -Before a.json -Scenario SystemVolume|WholeDisk [-InputPath needs.json] [-ProjectsPath report.json]
  handoff import|report -InputPath bundle.json [-After b.json]
  handoff record -InputPath bundle.json -After b.json -Checkpoint T1..T7|Day7|Day30 [-ReviewPath needs.json]
All support -Json and -OutputPath (new absolute .json outside scope). Export and record require output.
Offline unless projects verify or tasks advance uses -Online for explicitly approved public projects.
Only register/advance change task state. No installation, deletion or erase permission. 0 = report produced.
"@
}

function Invoke-Steward {
    param([hashtable]$Options)
    Set-StrictMode -Off
    $ErrorActionPreference = 'Stop'
    $command = ([string]$Options.Command).ToLowerInvariant()
    if ($Options.Online -and ($Options.Offline -or
        !(($command -eq 'projects' -and $Options.Action -eq 'verify') -or
          ($command -eq 'tasks' -and $Options.Action -eq 'advance')))) { throw 'Invalid online mode.' }
    if ($Options.Action -and $command -in 'diff','snapshot') { throw 'Unexpected subcommand.' }
    if ($Options.Share -and $command -notin 'inspect','snapshot') { throw 'Share requires inspect or snapshot.' }
    if ($command -eq 'handoff' -and $Options.Action -in 'export','record' -and !$Options.OutputPath) { throw 'A new OutputPath is required.' }
    if ($Options.OutputPath) {
        $null = Resolve-StewardPath $Options.OutputPath -NewFile -Outside $Options.Root
        if ($command -eq 'tasks' -and $Options.Action -in 'register','advance') { throw 'Save task state separately from observation reports.' }
    }
    switch ($command) {
        'workstation' {
            . (Join-Path $PSScriptRoot 'Architecture.ps1')
            $result=Invoke-CangeqWorkstation $Options
        }
        { $_ -in 'inspect','snapshot' } {
            . (Join-Path $PSScriptRoot 'StewardInspect.ps1')
            if (!$Options.Action) { $Options.Action = 'all' }
            $result = Invoke-StewardInspect $Options
        }
        'capacity' {
            . (Join-Path $PSScriptRoot 'StewardStorage.ps1')
            $result = Invoke-StewardStorage $Options
        }
        { $_ -in 'projects','tasks' } {
            . (Join-Path $PSScriptRoot 'StewardProjects.ps1')
            if ($command -eq 'tasks') {
                . (Join-Path $PSScriptRoot 'StewardTasks.ps1')
                $result = Invoke-StewardTasks $Options
            } else { $result = Invoke-StewardProjects $Options }
        }
        { $_ -in 'diff','reconcile','handoff' } {
            . (Join-Path $PSScriptRoot 'StewardReview.ps1')
            if ($command -eq 'handoff') {
                . (Join-Path $PSScriptRoot 'StewardHandoff.ps1')
                $result = Invoke-StewardHandoff $Options
            } else { $result = Invoke-StewardReview $Options }
        }
        default { throw 'Unknown Stewardship command.' }
    }
    if (!$result -or $result -is [array]) { throw 'Expected a single observation report.' }
    $outside = $result.OutsideRoots
    $result.PSObject.Properties.Remove('OutsideRoots')
    if ($Options.OutputPath) {
        $document=$result
        if ($result.OutputEnvelope) {
            $document=$result.OutputEnvelope
            $result.PSObject.Properties.Remove('OutputEnvelope')
        }
        Write-StewardJson $Options.OutputPath $document -Outside $outside
    }
    return $result
}

function Invoke-StewardCli {
    param([hashtable]$Options)
    Set-StrictMode -Off
    $ErrorActionPreference = 'Stop'
    try {
        if ($Options.Help -or $Options.Command -eq 'help') {
            $helpText = Get-StewardHelp
            if ($Options.Json) { [ordered]@{Ok=$true;Command='help';Text=$helpText} | ConvertTo-Json -Compress }
            else { $helpText }
        } else {
            $Options.Action = [string]$Options.Topic
            $result = Invoke-Steward $Options
            if ($Options.Json) { ConvertTo-Json -InputObject $result -Depth 48 -Compress }
            else {
                $result.Summary
                if ($result.Schema -eq 'cangeq.inspect/1' -and $result.Scope -eq 'all' -and !$Options.Detailed) {
                    'Use -Detailed for rows or -Json for a private snapshot. / 用 -Detailed 查看明细，-Json 输出私有快照。'
                } elseif ($result.Rows -and $Options.Command -in 'projects','tasks') {
                    $result.Rows | Format-Table Name,Status,Next,Details -Wrap | Out-String -Width 128
                } elseif ($result.Rows) { $result.Rows | Format-Table -Wrap | Out-String -Width 128 }
                if ($Options.OutputPath) { "Saved / 已保存 $($Options.OutputPath)" }
            }
        }
        $global:LASTEXITCODE = 0
    } catch {
        if ($Options.Json) { [ordered]@{Ok=$false;Command=$Options.Command;ExitCode=2;Error=$_.Exception.Message} | ConvertTo-Json -Compress }
        else { [Console]::Error.WriteLine($_.Exception.Message) }
        $global:LASTEXITCODE = 2
    }
}
