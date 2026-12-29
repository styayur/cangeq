#requires -Version 5.1
# No network, package manager, live user repositories, elevation or production settings.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$scriptPath = Join-Path $root 'scripts\Source-Preflight.ps1'
$temp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$base = Join-Path $temp ('cangeq-src-' + [guid]::NewGuid().ToString('N'))
$project = Join-Path $base 'sample project'
$utf8 = [Text.UTF8Encoding]::new($false)

function Check($Condition, [string]$Description) {
    if (!$Condition) { throw "Failed $Description" }
    Write-Output "PASS $Description"
}

function Invoke-FixtureGit {
    $output = & git.exe -C $project -c user.name=fixture -c user.email=fixture@example.invalid -c commit.gpgSign=false -c core.autocrlf=false -c core.hooksPath=NUL @args
    if ($LASTEXITCODE) { throw 'Failed preparing Git fixture' }
    $output
}

function Inspect([hashtable]$Options = @{}, [int]$ExitCode = 0) {
    if (!$Options.ContainsKey('Project')) { $Options.Project = $project }
    if (!$Options.ContainsKey('TargetVersion')) { $Options.TargetVersion = 'refs/remotes/origin/main' }
    $json = & $scriptPath @Options -Json
    if ($LASTEXITCODE -ne $ExitCode) { throw "Unexpected inspection exit $LASTEXITCODE" }
    $json | ConvertFrom-Json
}

function Test-ArchivedSource {
    # Import the production helpers in this local scope only. The HTTP boundary
    # is replaced here with an in-memory ZIP, never by a production test hook.
    . $scriptPath -Project $project
    function Test-PublicSource($Name, $Commit, $Files, $CrLf) {
        if ($writeDuringRequest) { [IO.File]::WriteAllText("$project\late.txt", 'delta', $utf8) }
        Test-SourceArchive $fixtureBytes $Files $CrLf
    }
    $writeDuringRequest = $false
    $targetVersion = 'HEAD'
    $recoveryCopy = ''
    $requiredFile = @()
    $repository = 'example/project'
    $completed = $false
    $online = $true
    Add-Type -AssemblyName System.IO.Compression
    foreach ($content in "base`n","wrong`n") {
        $stream = [IO.MemoryStream]::new()
        $zip = [IO.Compression.ZipArchive]::new($stream, [IO.Compression.ZipArchiveMode]::Create, $true)
        $writer = [IO.StreamWriter]::new($zip.CreateEntry('prefix/code.txt').Open(), $utf8)
        $writer.Write($content)
        $writer.Dispose()
        $zip.Dispose()
        $fixtureBytes = $stream.ToArray()
        $stream.Dispose()
        $result = Get-SourceInspection
        if ($content -eq "base`n") {
            Check ($result.Status -eq 'RemoteRecoverable' -and $result.Evidence.Remote -eq 'ArchiveVerified') 'Exact archive content and full tree'
            $writeDuringRequest = $true
            try {
                $result = Get-SourceInspection
                Check ($result.Status -eq 'Undetermined' -and $result.Issues -contains 'WorktreeChanged') 'Concurrent edits invalidate a clean recovery result'
            } finally {
                $writeDuringRequest = $false
                [IO.File]::Delete("$project\late.txt")
            }
        } else {
            Check ($result.Status -eq 'Undetermined' -and $result.Issues -contains 'ArchiveMismatch') 'Wrong blob never accepted'
        }
    }
    $denied = [Management.Automation.ErrorRecord]::new([UnauthorizedAccessException]::new('private'), 'fixture',
        [Management.Automation.ErrorCategory]::PermissionDenied, $null)
    Check ((Get-InspectionIssue $denied) -eq 'AccessDenied') 'Access denial classification hides raw exception'
}

$priorGlobal = $env:GIT_CONFIG_GLOBAL
$priorSystem = $env:GIT_CONFIG_NOSYSTEM
[void][IO.Directory]::CreateDirectory($project)
try {
    $env:GIT_CONFIG_GLOBAL = 'NUL'
    $env:GIT_CONFIG_NOSYSTEM = '1'
    Invoke-FixtureGit init -q --initial-branch=main --template=
    [IO.File]::WriteAllText("$project\code.txt", "base`n", $utf8)
    Invoke-FixtureGit add code.txt
    Invoke-FixtureGit commit -qm base
    Invoke-FixtureGit update-ref refs/remotes/origin/main HEAD
    $indexPath = "$project\.git\index"
    $before = [IO.File]::GetLastWriteTimeUtc($indexPath)
    $hash = (Get-FileHash -LiteralPath $indexPath).Hash
    $clean = Inspect
    Check ($clean.Status -eq 'Undetermined' -and $clean.Evidence.Remote -eq 'Offline' -and $clean.Issues -contains 'RemoteNotVerified') 'No online assumption from a cached reference'
    Check ($before -eq [IO.File]::GetLastWriteTimeUtc($indexPath) -and $hash -eq (Get-FileHash -LiteralPath $indexPath).Hash) 'No optional index refresh'
    Test-ArchivedSource

    $report = "$base\report.json"
    $result = Inspect @{ OutputPath=$report; RequiredFile=@('missing.lock') }
    Check ($result.Issues -contains 'RequiredFileMissing' -and ($result.Evidence.MissingRequired -eq 1)) 'Missing external build input'
    $saved = [IO.File]::ReadAllText($report)
    Check (!(Inspect @{ OutputPath=$report } 2).Ok -and [IO.File]::ReadAllText($report) -ceq $saved) 'Never replace existing report'
    Check (!(Inspect @{ OutputPath="$project\report.json" } 2).Ok -and ![IO.File]::Exists("$project\report.json")) 'Report cannot change the observed project'
    $shortPath = "$base\QXZOMB~9"
    Check (!(Inspect @{ Project=$shortPath; OutputPath="$base\alias.json" } 2).Ok -and ![IO.File]::Exists("$base\alias.json")) 'Require long paths when writing a report'
    Check (!(Inspect @{ RequiredFile=@('..\report.json') } 2).Ok) 'Reject escaping relative file'
    Check (!(Inspect @{ Project='\\example.invalid\share\project' } 2).Ok) 'Reject network path before access'
    Check (!(Inspect @{ TargetVersion='--help' } 2).Ok) 'Reject Git options in place of refs'
    Check (!(Inspect @{ Online=$true; Repository='host/path?secret' } 2).Ok) 'Reject arbitrary remote destination'
    Check (!(Inspect @{ Online=$true; Offline=$true; Repository='example/project' } 2).Ok) 'Reject conflicting network consent'

    $absent = @(90..65 | ForEach-Object { ([char]$_).ToString() + ':\' } | Where-Object { $_ -notin [Environment]::GetLogicalDrives() })
    if (!$absent.Count) { throw 'Missing drive fixture unavailable' }
    $missing = Inspect @{ Project=($absent[0]+'missing') }
    Check ($missing.Status -eq 'Undetermined' -and $missing.Issues -contains 'VolumeUnavailable') 'Absent volume never reports a clean checkout'

    $copy = "$base\copy"
    Invoke-FixtureGit clone -q --no-hardlinks $project $copy
    $result = Inspect @{ RecoveryCopy=$copy }
    Check ($result.Evidence.Copy.Media -eq 'SameDisk' -and $result.Evidence.Copy.ContainsCommit -and $result.Status -eq 'Undetermined') 'Same-disk copy cannot establish remote recovery'
    $oldProject = $project
    $project = $copy
    Invoke-FixtureGit mv code.txt renamed.txt
    Invoke-FixtureGit commit -qm rename
    Invoke-FixtureGit update-ref refs/remotes/origin/next HEAD
    Invoke-FixtureGit switch -q --detach 'HEAD^'
    $result = Inspect @{ Completed=$true; TargetVersion='refs/remotes/origin/next'; RequiredFile='code.txt' }
    Check ($result.Status -eq 'Undetermined' -and $result.Issues -contains 'RequiredFileOutsideTarget') 'Target dropped required file still present in older checkout'
    $project = $oldProject

    [IO.File]::WriteAllText("$project\next.ps1", 'future', $utf8)
    $result = Inspect @{ Completed=$true }
    Check ($result.Status -eq 'PendingDelta' -and $result.Evidence.Untracked -eq 1) 'Unique untracked source defeats completion flag'
    Invoke-FixtureGit add next.ps1
    [IO.File]::AppendAllText("$project\next.ps1", ' delta', $utf8)
    $result = Inspect
    Check ($result.Evidence.Staged -eq 1 -and $result.Evidence.Unstaged -eq 1) 'Separate staged and unstaged changes'
    Invoke-FixtureGit add next.ps1
    Invoke-FixtureGit commit -qm development
    $result = Inspect @{ Completed=$true }
    Check ($result.Status -eq 'PendingDelta' -and $result.Evidence.HeadOnlyCommits -eq 1) 'Unpublished commit with unique source'
    $tree = Invoke-FixtureGit rev-parse 'HEAD^{tree}'
    $squash = Invoke-FixtureGit commit-tree $tree -p refs/remotes/origin/main -m squashed
    Invoke-FixtureGit update-ref refs/remotes/origin/main $squash
    $result = Inspect @{ Completed=$true }
    Check ($result.Status -eq 'Completed' -and $result.Evidence.HeadCommit -ne $result.Evidence.TargetCommit -and $result.Evidence.HeadTree -eq $result.Evidence.TargetTree) 'Squash merge with identical tree'

    [IO.File]::WriteAllText("$project\.gitignore", "ignored.lock`n", $utf8)
    [IO.File]::WriteAllText("$project\ignored.lock", 'local', $utf8)
    Invoke-FixtureGit add .gitignore
    Invoke-FixtureGit commit -qm ignore
    Invoke-FixtureGit update-ref refs/remotes/origin/main HEAD
    $result = Inspect @{ Completed=$true; RequiredFile=@('ignored.lock') }
    Check ($result.Status -eq 'Undetermined' -and $result.Issues -contains 'RequiredFileOutsideTarget' -and $result.Issues -contains 'ReviewIgnoredEntries') 'Ignored input absent from target tree'
    [IO.File]::WriteAllText("$project\pointer", "version https://git-lfs.github.com/spec/v1`noid sha256:$('0'*64)`nsize 1`n", $utf8)
    Invoke-FixtureGit add pointer
    Invoke-FixtureGit commit -qm pointer
    Invoke-FixtureGit update-ref refs/remotes/origin/main HEAD
    $result = Inspect @{ Completed=$true }
    Check ($result.Status -eq 'Undetermined' -and $result.Issues -contains 'LfsContentUnverified') 'LFS pointer without large-file payload'

    $linked = "$base\linked"
    Invoke-FixtureGit worktree add --quiet --detach $linked HEAD
    $secondary = Inspect @{ Project=$linked }
    $primary = Inspect
    Check ($primary.Evidence.SharedHistory -and $secondary.Evidence.SharedHistory -and $secondary.Issues -contains 'ExternalGitDirectory') 'Main and linked worktrees share the object database'
    $junction = "$base\redirect"
    $null = New-Item -ItemType Junction -Path $junction -Target $project
    try {
        $result = Inspect @{ Project=$junction }
        Check ($result.Issues -contains 'ReparsePoint' -and !(Inspect @{ OutputPath="$junction\report.json" } 2).Ok) 'Do not follow junctions on input or output'
    } finally { [IO.Directory]::Delete($junction) }
    [IO.File]::AppendAllText("$project\.git\config", "`n[include]`n path = external-config`n", $utf8)
    Check ((Inspect).Issues -contains 'UnsupportedGitConfig') 'Reject includes before Git reads configuration'

    $project = "$base\unborn"
    [void][IO.Directory]::CreateDirectory($project)
    Invoke-FixtureGit init -q --initial-branch=main --template=
    [IO.File]::WriteAllText("$project\new.ps1", 'source', $utf8)
    $pending = Inspect @{ Completed=$true; TargetVersion='HEAD' }
    Check ($pending.Status -eq 'PendingDelta' -and $pending.Evidence.Untracked -eq 1 -and !$pending.Evidence.HeadCommit) 'Unborn HEAD retains unique source'
} finally {
    $env:GIT_CONFIG_GLOBAL = $priorGlobal
    $env:GIT_CONFIG_NOSYSTEM = $priorSystem
    if ([IO.Path]::GetDirectoryName($base) -eq $temp.TrimEnd('\') -and
        [IO.Path]::GetFileName($base) -match '^cangeq-src-[a-f0-9]{32}$') {
        Remove-Item -LiteralPath $base -Recurse -Force
    }
}
exit 0
