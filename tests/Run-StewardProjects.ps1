#requires -Version 5.1
param([switch]$Scale)
if ($Scale -and ($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted')) { throw 'Scale fixtures require a disposable GitHub runner.' }
# Synthetic projects only. No services, installs, profiles or credential helpers.
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'scripts/Steward.Common.ps1')
. (Join-Path $root 'scripts/StewardProjects.ps1')
. (Join-Path $root 'scripts/StewardTasks.ps1')
$parent = Resolve-StewardPath ([IO.Path]::GetTempPath()) -Directory
$base = Join-Path $parent ('cangeq-projects-' + [guid]::NewGuid().ToString('N'))
$tree = "$base\fixtures"
$repo = "$tree\开发 project"
$copy = "$tree\copy"
$second = "$tree\second"
$linked = "$tree\linked"
$ledger = "$base\ledger.json"
$inputFile = "$base\input.json"
$utf8 = [Text.UTF8Encoding]::new($false)
$script:checked = 0
$script:archiveMismatch = $false
function Confirm-StewardResult($Condition,[string]$Description) {
    if (!$Condition) { throw "Failed $Description" }
    $script:checked++
    Write-Host "PASS $Description"
}
function Invoke-Fixture([string]$FixtureDir) {
    $out = & git.exe -C $FixtureDir -c user.name=fixture -c user.email=fixture@example.invalid -c core.hooksPath=NUL -c core.autocrlf=false -c commit.gpgSign=false @args
    if ($LASTEXITCODE) { throw 'Could not create local Git fixture.' }
    $out
}
function Save-Input($Value) {
    [IO.File]::WriteAllText($inputFile,(ConvertTo-Json -InputObject $Value -Depth 16 -Compress),$utf8)
}
function Invoke-Batch([object[]]$Entries,[switch]$Verify,[string]$Filter) {
    Save-Input @{SchemaVersion=1;Projects=$Entries}
    $action = if ($Verify) { 'verify' } else { 'recovery-plan' }
    Invoke-StewardProjects @{Action=$action;InputPath=$inputFile;Online=[bool]$Verify;Filter=$Filter}
}
# Substitution at the HTTP boundary only. Genesis checks actual blob identities in memory.
function Invoke-StewardArchive($Repository,$Commit,$Files,$CrLf) {
    if (!$Repository.StartsWith('sample/')) { throw 'Unexpected remote' }
    if ($script:archiveMismatch) { return $false }
    Test-SourceArchive $archiveBytes $Files $CrLf
}
function Get-StewardPublicRef($Repository,$PublicRef,$Commit) {
    if ($Repository -eq 'sample/limited') { return 'RateLimited' }
    'Matched'
}
function Invoke-Ledger($Action,$Id='t1',[switch]$Online,[string]$Filter) {
    Invoke-StewardTasks @{Action=$Action;Id=$Id;InputPath=$inputFile;StatePath=$ledger;Online=[bool]$Online;Filter=$Filter}
}
$priorGlobal = $env:GIT_CONFIG_GLOBAL
$priorSystem = $env:GIT_CONFIG_NOSYSTEM
$priorCount = $env:GIT_CONFIG_COUNT
try {
    $env:GIT_CONFIG_GLOBAL = 'NUL'
    $env:GIT_CONFIG_NOSYSTEM = '1'
    $env:GIT_CONFIG_COUNT = '0'
    [void][IO.Directory]::CreateDirectory($repo)
    Invoke-Fixture $repo init -q --initial-branch=main --template=
    [IO.File]::WriteAllText("$repo\code.lock","hello`n",$utf8)
    Invoke-Fixture $repo add code.lock
    Invoke-Fixture $repo commit -qm base
    Invoke-Fixture $repo update-ref refs/remotes/origin/main HEAD
    Invoke-Fixture $repo clone -q --no-hardlinks $repo $copy
    Invoke-Fixture $repo clone -q --no-hardlinks $repo $second
    Invoke-Fixture $repo archive --format=zip --prefix=fixture/ "--output=$base\sample.zip" HEAD
    $archiveBytes = [IO.File]::ReadAllBytes("$base\sample.zip")
    $item = @{Path=$repo;TargetVersion='refs/remotes/origin/main';Repository='sample/one';Public=$true;PublicRef='heads/main'}
    $done = @{Path=$copy;TargetVersion='refs/remotes/origin/main';Repository='sample/two';Completed=$true}
    $other = @{Path=$second;TargetVersion='refs/remotes/origin/main';Repository='sample/limited';Public=$true;PublicRef='heads/main'}
    $indexHash = (Get-FileHash -LiteralPath "$repo\.git\index").Hash
    $local = Invoke-StewardProjects @{Action='discover';Root=$tree}
    Confirm-StewardResult ($local.TotalProjects -eq 3 -and $local.TotalTargets -eq 3) 'Explicit root discovery'
    $batch = Invoke-Batch @($item,$done)
    Confirm-StewardResult ($batch.Rows.Status -contains 'Undetermined' -and $batch.Rows.Status -contains 'Completed') 'Completion separate from remote proof'
    $batch = Invoke-Batch @($item,$other,$done) -Verify
    Confirm-StewardResult ($batch.TotalProjects -eq 3 -and $batch.Rows.Status -contains 'RemoteRecoverable' -and $batch.Rows.Details -contains 'PublicRefRateLimited' -and $batch.Rows.Details -contains 'PublicConsentRequired') 'Partial online result, rate limit and explicit consent'
    Confirm-StewardResult ($indexHash -ceq (Get-FileHash -LiteralPath "$repo\.git\index").Hash) 'Observation preserves Git index'
    $duplicates=Invoke-Batch @($item,$item,$item,$item,$item) -Verify
    Confirm-StewardResult ($duplicates.TotalTargets -eq 5 -and $duplicates.Network.Refs -eq 1 -and $duplicates.Network.Archives -eq 1 -and $duplicates.Network.Reused -eq 4) 'Same-run proof reuse retains all targets'
    $malformed = $item.Clone()
    $malformed.Public = @($true)
    $rejected = (Invoke-Batch $malformed -Verify).Rows[0]
    Confirm-StewardResult ($rejected.Status -eq 'Undetermined' -and $rejected.Details -eq 'PublicConsentRequired' -and $rejected.Targets[0].Evidence.Reference -eq 'NotChecked') 'An array containing true cannot authorize public verification'
    $malformed.Public = $false
    $malformed.Completed = @($true)
    Confirm-StewardResult ((Invoke-Batch $malformed).Rows[0].Details -eq 'InvalidCompletionFlag') 'An array containing true cannot mark completion'
    $batch = Invoke-Batch @($item,$done) -Filter Excluded
    Confirm-StewardResult ($batch.TotalTargets -eq 2 -and $batch.Rows.Count -eq 1 -and $batch.Rows[0].Status -eq 'Completed') 'Filter preserves denominator'
    $item.Rebuild = @{Commit=(Invoke-Fixture $repo rev-parse HEAD);Result='Passed';CheckedUtc='2026-01-01T00:00:00Z';Evidence='isolated fixture'}
    $item.RequiredFile = @('absent.lock')
    $item.RecoveryCopy = $copy
    $target = (Invoke-Batch $item).Rows[0].Targets[0]
    Confirm-StewardResult ($target.Evidence.Copy.Media -eq 'SameDisk' -and $target.Evidence.MissingRequired -contains 'absent.lock' -and $target.Evidence.LockFiles -contains 'code.lock') 'Same-disk copy and missing input'
    Confirm-StewardResult ($target.Evidence.Rebuild.Source -eq 'UserReported' -and $target.Evidence.HistoryIntegrity -eq 'LocalConnectivityChecked') 'Separate local connectivity and user rebuild receipt'
    $item.Remove('RequiredFile')
    $item.RecoveryCopy = "$base\offline"
    Confirm-StewardResult ((Invoke-Batch $item).Rows[0].Details -match 'CopyUnavailable') 'Unavailable backup never promoted'
    $item.Remove('RecoveryCopy')
    $priorPath = $env:Path
    try {
        $env:Path = "$env:SystemRoot\System32"
        Confirm-StewardResult ((Invoke-Batch $item).Rows[0].Details -match 'GitUnavailable') 'Missing Git remains an explicit gap'
    } finally { $env:Path = $priorPath }
    $item.TargetVersion = 'refs/heads/missing'
    Confirm-StewardResult ((Invoke-Batch $item).Rows[0].Details -match 'TargetUnresolved') 'Unresolved target'
    $item.TargetVersion = 'refs/remotes/origin/main'
    [IO.File]::WriteAllText("$repo\candidate.ps1",'pending',$utf8)
    $item.Completed = $true
    $pending = (Invoke-Batch @($item,$done) -Filter Pending).Rows[0]
    Confirm-StewardResult ($pending.Status -eq 'PendingDelta' -and $pending.Targets[0].Evidence.Changes[0].Path -eq 'candidate.ps1') 'Untracked source overrides completion'
    Invoke-Fixture $repo switch -q -c next
    Invoke-Fixture $repo add candidate.ps1
    Invoke-Fixture $repo commit -qm change
    Invoke-Fixture $repo switch -q main
    $pending = (Invoke-Batch $item).Rows[0]
    Confirm-StewardResult ($pending.Status -eq 'PendingDelta' -and !$pending.Targets[0].Evidence.Changes.Count -and $pending.Details -match 'ReviewLocalBranches') 'Other pending branch on a clean checkout'
    $newTree = Invoke-Fixture $repo rev-parse 'next^{tree}'
    $squash = Invoke-Fixture $repo commit-tree $newTree -p main -m equaltree
    Invoke-Fixture $repo update-ref refs/remotes/origin/main $squash
    Invoke-Fixture $repo switch -q next
    $target = (Invoke-Batch $item).Rows[0].Targets[0]
    Confirm-StewardResult ($target.Status -eq 'Completed' -and $target.Evidence.TreeEquivalent -and $target.Evidence.HeadCommit -ne $target.Evidence.TargetCommit) 'Equivalent tree after squash'
    Invoke-Fixture $repo worktree add --quiet --detach $linked HEAD
    [IO.File]::WriteAllText("$linked\delta.txt",'change',$utf8)
    $pair = Invoke-Batch @($item,@{Path=$linked;TargetVersion='HEAD'})
    Confirm-StewardResult ($pair.TotalProjects -eq 1 -and $pair.Rows[0].Histories.Count -eq 1 -and $pair.Rows[0].Targets.Count -eq 2 -and $pair.Rows[0].Status -eq 'PendingDelta' -and $pair.Rows[0].Targets[1].Evidence.Detached) 'Shared history with distinct worktree delta'
    $orphan = Invoke-Batch @{Path=$linked;TargetVersion='HEAD'}
    Confirm-StewardResult ($orphan.Rows[0].Details -match 'MainWorktreeRequired') 'No probing unselected main worktree'
    if ($Scale) {
        $clock=[Diagnostics.Stopwatch]::StartNew()
        $across=if ($base.StartsWith('C:',[StringComparison]::OrdinalIgnoreCase)) { 'D:\' } else { 'C:\' }
        $peerPath=Join-Path $across ('cangeq-linked-'+[guid]::NewGuid().ToString('N'))
        Invoke-Fixture $repo worktree add --quiet --detach $peerPath HEAD
        [IO.File]::WriteAllText("$peerPath\work.txt",'delta',$utf8)
        $entries=@($item)
        foreach ($i in 1..92) {
            $dir="$tree\clone-$i"
            Invoke-Fixture $copy clone -q --no-hardlinks $copy $dir
            $t=@{Path=$dir;TargetVersion='HEAD';Completed=$false}
            switch ($i) {
                1 {
                    [IO.File]::AppendAllText("$dir\code.lock",'local change',$utf8)
                    Invoke-Fixture $dir stash push -q -m saved
                }
                2 {
                    $ptr="version https://git-lfs.github.com/spec/v1"+[char]10+"oid sha256:"+('0'*64)+[char]10+"size 123"+[char]10
                    [IO.File]::WriteAllText("$dir\lfs.bin",$ptr,$utf8)
                    Invoke-Fixture $dir add lfs.bin
                    Invoke-Fixture $dir commit -qm lfs
                }
                3 {
                    $hash=Invoke-Fixture $dir rev-parse HEAD
                    Invoke-Fixture $dir update-index --add --cacheinfo "160000,$hash,dependency"
                    Invoke-Fixture $dir commit -qm submodule
                }
                4 { $t.RequiredFile=@('absent.lock') }
                5 {
                    Invoke-Fixture $dir switch -q -c work
                    [IO.File]::AppendAllText("$dir\code.lock",'pending branch',$utf8)
                    Invoke-Fixture $dir commit -qam work
                    Invoke-Fixture $dir switch -q main
                }
                6 { $t.Public=$true;$t.Repository='sample/limited';$t.PublicRef='heads/main' }
            }
            $entries+=@($t)
        }
        $entries+=@(@{Path="$tree\unavailable"},@{Path=$linked;TargetVersion='HEAD'},@{Path=$peerPath;TargetVersion='HEAD'})
        $large=Invoke-Batch $entries -Verify
        $issues=$large.Rows.Details -join ' '
        if ($issues -match 'BatchTimeout') { throw 'Scale fixture exceeded budget.' }
        Confirm-StewardResult ($large.TotalTargets -eq 96 -and $large.TotalProjects -eq 94 -and $large.Batches.Count -eq 2) '96 targets in two real Git batches with unavailability retained'
        foreach ($gap in 'ReviewStash','LfsContentUnverified','SubmoduleUnverified','RequiredFileMissingOrUntracked','ReviewLocalBranches','PublicRefRateLimited','SharedHistory') {
            Confirm-StewardResult ($issues.Contains($gap)) "Batch reports $gap"
        }
        $cross=@($large.Rows|Where-Object Name -eq 'sample/one')[0]
        Confirm-StewardResult ($cross.Targets.Count -eq 3 -and $cross.Status -eq 'PendingDelta' -and $cross.Targets[0].Evidence.TreeEquivalent) 'Cross-volume linked worktree across batch boundary and equivalent squash'
        Write-Host "Scale elapsed ms $($clock.ElapsedMilliseconds) targets $($large.TotalTargets) projects $($large.TotalProjects) simulated HTTP"
    }
    $done.Public = $true
    $done.PublicRef = 'heads/main'
    $task = @{
        SchemaVersion=1;Id='t1';Source='Codex';OwnershipConfirmed=$true;WorkDirectory=$copy
        Projects=@($done);Retention='Review';Shared=@("$base\shared");Open=@();Activity=@('manual review')
        Deliverables=@(@{Path="$copy\code.lock";DeliveredTo="$base\outside.lock"})
    }
    [void][IO.Directory]::CreateDirectory("$base\shared")
    Save-Input $task
    $first = Invoke-Ledger register
    Confirm-StewardResult ($first.Revision -eq 1 -and $first.Rows[0].Details -match 'DeliveryUnverified') 'A single deliverable stays protected'
    Confirm-StewardResult (!(Invoke-Ledger register).Changed) 'Repeated registration is idempotent'
    $null = New-Item -ItemType HardLink -Path "$base\outside.lock" -Target "$copy\code.lock"
    Confirm-StewardResult ((Invoke-Ledger preview).Rows[0].Details -match 'DeliveryUnverified') 'Hard link never substitutes for delivered output'
    [IO.File]::Delete("$base\outside.lock")
    [IO.File]::Copy("$copy\code.lock","$base\outside.lock")
    Confirm-StewardResult ((Invoke-Ledger advance).Rows[0].Status -eq 'Delivered') 'Delivered copy matches'
    Confirm-StewardResult (!(Invoke-Ledger advance).Changed) 'Unverified archives cannot promote'
    Confirm-StewardResult ((Invoke-Ledger advance -Online).Rows[0].Status -eq 'Verified') 'Explicit verification'
    Confirm-StewardResult ((Invoke-Ledger advance).Rows[0].Status -eq 'Retired') 'User retirement review'
    Confirm-StewardResult ((Invoke-Ledger advance -Online).Rows[0].Status -eq 'Reclaimable') 'Online recheck before suggestion'
    $beforeRead = (Get-FileHash -LiteralPath $ledger).Hash
    Confirm-StewardResult ((Invoke-Ledger list -Filter Excluded).Rows.Count -eq 1 -and $beforeRead -eq (Get-FileHash -LiteralPath $ledger).Hash) 'Read-only migration exclusion'
    $script:archiveMismatch = $true
    $revoked = Invoke-Ledger advance -Online
    $script:archiveMismatch = $false
    $offline = (Invoke-Ledger list).Rows[0]
    Confirm-StewardResult ($revoked.Changed -and $revoked.Rows[0].Details -match 'ArchiveRequired' -and !$offline.CanExclude -and $offline.RecordedStage -eq 'Active' -and !$offline.VerifiedAt) 'Failed refresh withdraws previous exclusion on subsequent offline reads'
    $null = Invoke-Ledger advance
    $null = Invoke-Ledger advance -Online
    $null = Invoke-Ledger advance
    Confirm-StewardResult ((Invoke-Ledger advance -Online).Rows[0].Status -eq 'Reclaimable') 'Reinstatement requires a new complete review'
    $peer = $task.Clone()
    $peer.Id = 't2'
    $peer.Source = 'Qoder'
    $peer.OwnershipConfirmed = $false
    $peer.WorkDirectory = $second
    $peer.Projects = @($other,$item)
    $peer.Open = @('external resource')
    Save-Input $peer
    $peerReview = (Invoke-Ledger register t2).Rows[0]
    Confirm-StewardResult ($peerReview.Targets.Count -eq 2 -and $peerReview.Details -match 'OwnerUnconfirmed' -and $peerReview.Details -match 'UnresolvedDependencies') 'Multi-project task with uncertain owner and dependency'
    $shared = (Invoke-Ledger preview).Rows[0]
    Confirm-StewardResult (!$shared.CanExclude -and $shared.BlockedBy -contains 't2' -and $shared.Status -ne 'Reclaimable') 'New shared reference retracts suggestion'
    [IO.File]::WriteAllText("$copy\local.ps1",'candidate',$utf8)
    $again = (Invoke-Ledger list -Filter Pending).Rows[0]
    Confirm-StewardResult ($again.Status -eq 'Active' -and !$again.CanExclude -and $again.Details -match 'EvidenceChanged') 'New source after verification reopens review'
    $task.Retention = 'Forever'
    Save-Input $task
    $conflict = $false
    try { $null = Invoke-Ledger register } catch { $conflict = $_.Exception.Message -like 'Task already exists*' }
    Confirm-StewardResult $conflict 'Explicit revision required for edits'
    $task.ExpectedRevision = (Invoke-Ledger list).Revision
    Save-Input $task
    $kept = Invoke-Ledger register
    Confirm-StewardResult ($kept.Changed -and $kept.Rows[0].Details -match 'RetentionForever') 'Manual permanent retention'
    Write-Host "Stewardship P2/P3 $script:checked checks passed"
} finally {
    $env:GIT_CONFIG_COUNT = $priorCount
    $env:GIT_CONFIG_NOSYSTEM = $priorSystem
    $env:GIT_CONFIG_GLOBAL = $priorGlobal
    $absolute = [IO.Path]::GetFullPath($base)
    if ([IO.Path]::GetDirectoryName($absolute) -eq $parent -and [IO.Path]::GetFileName($absolute) -match '^cangeq-projects-[a-f0-9]{32}$') {
        Remove-Item -LiteralPath $absolute -Recurse -Force
    }
}
exit 0
