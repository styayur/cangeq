#requires -Version 5.1
# Only run against a locally built or independently verified archive.
param([Parameter(Mandatory)][string]$Archive,[switch]$Hosted,[string]$Screenshots)
$ErrorActionPreference='Stop'
if ($Hosted -and $env:GITHUB_ACTIONS -ne 'true') { throw 'Use disposable CI for live observation.' }
$fixture=Join-Path ([IO.Path]::GetTempPath()) ('cangeq-zip-'+[guid]::NewGuid().ToString('N'))
$pkg=Join-Path $fixture 'zip'
$null=[IO.Directory]::CreateDirectory($fixture)
function Test-BundleCommand {
    $raw=& "$pkg\cangeq.ps1" @args -Json
    if ($LASTEXITCODE) { throw "Bundle command failed: $raw" }
    $raw | ConvertFrom-Json
}
function Save-Fixture($Name,$Content) {
    [IO.File]::WriteAllText("$fixture\$Name.json",($Content | ConvertTo-Json -Depth 20))
}
$session=$env:WHINSET_SESSION_LOG_ROOT
$oldSettings=$env:WHINSET_STORAGE_CONFIG
try {
    Expand-Archive -LiteralPath $Archive -DestinationPath $pkg
    $env:WHINSET_SESSION_LOG_ROOT="$fixture\logs"
    $env:WHINSET_STORAGE_CONFIG="$fixture\private.json"
    Push-Location $fixture
    try {
        $info=Get-Content "$pkg\cangeq-release.json" -Raw | ConvertFrom-Json
        if ($info.Archive -cne [IO.Path]::GetFileName($Archive)) { throw 'Archive identity mismatch.' }
        if ($Hosted) {
            # First command from the ZIP. Does not depend on Git, Python, PATH tools or WinGet.
            $path=$env:Path
            try {
                $env:Path="$env:SystemRoot\System32;$env:SystemRoot\System32\WindowsPowerShell\v1.0"
                $seen=Test-BundleCommand inspect storage
                $old=Test-BundleCommand workstation capture -OutputPath "$fixture\old.json"
                $preview=Test-BundleCommand workstation preview -InputPath "$fixture\old.json" -ExpectedReviewHash $old.Sha256
                if ($preview.Sha256 -cne $old.Sha256 -or $preview.EraseAuthorized) { throw 'Untrusted portable review.' }
                $fresh=Test-BundleCommand workstation refresh -InputPath "$fixture\old.json" -OutputPath "$fixture\refreshed.json"
                if (!$fresh.Sha256 -or !(Test-Path -LiteralPath "$fixture\refreshed.json")) { throw 'Refresh failed.' }
                'PASS offline workstation capture, preview, refresh from ZIP'
                if (!$seen.SystemDrive -or $seen.Schema -ne 'cangeq.inspect/1') { throw 'Offline start failed.' }
            } finally { $env:Path=$path }
            'PASS minimal offline storage observation from extracted ZIP'
        }
        $help=Test-BundleCommand help handoff
        if (!$help.Text.Contains('handoff record')) { throw 'Missing help.' }
        $paths=@("$fixture\pending","$fixture\done")
        $targets=@(foreach ($path in $paths) {
            $null=[IO.Directory]::CreateDirectory($path)
            & git.exe -C $path init -q -b main
            [IO.File]::WriteAllText("$path\src.txt",'Synthetic')
            & git.exe -C $path add src.txt
            & git.exe -C $path -c core.hooksPath=NUL -c user.name=fixture -c user.email=test@example.invalid -c commit.gpgSign=false commit -qm seed
            & git.exe -C $path update-ref refs/remotes/origin/main HEAD
            if ($LASTEXITCODE) { throw 'Failed creating synthetic checkout.' }
            @{Path=$path;TargetVersion='refs/remotes/origin/main';Completed=$true}
        })
        [IO.File]::WriteAllText("$fixture\pending\next.ps1",'# synthetic')
        Save-Fixture targets @{SchemaVersion=1;Projects=$targets}
        $report=Test-BundleCommand projects recovery-plan -InputPath "$fixture\targets.json" -OutputPath "$fixture\projects.json"
        if ($report.Rows.Status -notcontains 'PendingDelta' -or $report.Rows.Status -notcontains 'Completed') { throw 'Source classification failed.' }
        Save-Fixture task @{SchemaVersion=1;Id='candidate';WorkDirectory=$paths[0];Source='Codex';Retention='Review'
            OwnershipConfirmed=$true;Shared=@();Open=@('release input');Activity=@('next version')
            Projects=@($targets[0]);Deliverables=@();NoUniqueOutputs='Source only'}
        $null=Test-BundleCommand tasks register -StatePath "$fixture\ledger.json" -InputPath "$fixture\task.json"
        $review=Test-BundleCommand tasks preview -Id candidate -StatePath "$fixture\ledger.json"
        if ($review.Rows[0].Details -notmatch 'UnresolvedDependencies' -or $review.Rows[0].CanExclude) { throw 'Unresolved dependency omitted.' }
        $sample=Test-BundleCommand capacity scan -Root $paths[0]
        if (!$sample.LogicalBytes) { throw 'Workspace scan returned no data.' }
        Save-Fixture budget @{DataBytes=$sample.LogicalBytes;DownloadBytes=16;UnpackBytes=24;ParallelBuildBytes=48;RollbackBytes=64;ReserveBytes=128;AvailableBytes=256}
        $budget=Test-BundleCommand capacity budget -InputPath "$fixture\budget.json"
        if ($budget.Status -ne 'Shortfall') { throw 'Wrong destination margin.' }
        foreach ($version in '1.0','2.0') {
            Save-Fixture $version @{Schema='cangeq.inspect/1';EndedUtc=[datetime]::UtcNow.ToString('o');Scope='all';Privilege='Standard'
                Volumes=@(@{Drive='C:';VolumeId='vol';DiskId='disk';Status='Observed'});SystemDrive='C:'
                Rows=@(@{Kind='Software';Key='Tool';Scope='User';Source='Test';Value=$version;Status='Observed'})}
        }
        $null=Test-BundleCommand handoff export -Before "$fixture\1.0.json" -Scenario WholeDisk -ProjectsPath "$fixture\projects.json" -OutputPath "$fixture\transfer.json"
        $back=Test-BundleCommand handoff import -InputPath "$fixture\transfer.json" -After "$fixture\2.0.json"
        if ($back.Rows.Status -notcontains 'PendingDelta' -or $back.Rows.Status -notcontains 'VersionChanged') { throw 'Transfer did not retain source and drift.' }
        if ((Test-Path "$fixture\logs") -or (Test-Path "$fixture\private.json")) { throw 'Unexpected session or settings.' }
        $legacy=& "$pkg\whinset.ps1" version -Json | ConvertFrom-Json
        if ($LASTEXITCODE -or $legacy.Version -cne $info.Version -or (Test-BundleCommand version).Version -cne $info.Version) { throw 'CLI identity differs.' }
        & "$pkg\tests\Run-Architecture.ps1"
        if ($LASTEXITCODE) { throw 'Architecture bundle check failed.' }
        & "$pkg\tests\Run-StewardGui.ps1" -Screenshots $Screenshots
        & "$pkg\tests\Run-StewardReview.ps1"
        if ($LASTEXITCODE) { throw 'Rehearsal failed.' }
        if ($Hosted -and $env:RUNNER_ENVIRONMENT -eq 'github-hosted') {
            # Start each packaged entry on disposable Windows. Close the top-level
            # WPF window without pressing any deployment or consent control.
            foreach ($switch in '-Capture','-Restore','-Steward','-Classic') {
                $launcher=Start-Process -FilePath "$env:SystemRoot\System32\cmd.exe" -ArgumentList "/d /c cangeq-GUI.cmd $switch" -WorkingDirectory $pkg -WindowStyle Hidden -PassThru
                $watch=[Diagnostics.Stopwatch]::StartNew()
                $closed=$false
                while (!$launcher.HasExited -and $watch.Elapsed.TotalSeconds -lt 60) {
                    Start-Sleep -Milliseconds 400
                    $child=Get-CimInstance Win32_Process -Filter "ParentProcessId=$($launcher.Id) AND Name='powershell.exe'" | Select-Object -First 1
                    if (!$child) { continue }
                    $window=Get-Process -Id $child.ProcessId -ErrorAction Stop
                    if ($window.MainWindowHandle -and $window.MainWindowTitle -match 'cangeq|Whinset') {
                        $closed=$window.CloseMainWindow()
                        break
                    }
                }
                if (!$closed -or !$launcher.WaitForExit(30000) -or $launcher.ExitCode) {throw "Packaged WPF launch failed $switch"}
                Write-Output "PASS packaged entry $switch startup and close only"
            }
        }
        "PASS $($info.Tag) extracted ZIP workflow, no live deployment"
    } finally { Pop-Location }
} finally {
    $env:WHINSET_SESSION_LOG_ROOT=$session
    $env:WHINSET_STORAGE_CONFIG=$oldSettings
    $base=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
    if ([IO.Path]::GetDirectoryName($fixture) -eq $base -and [IO.Path]::GetFileName($fixture) -match '^cangeq-zip-[0-9a-f]{32}$') {
        Remove-Item -LiteralPath $fixture -Recurse -Force
    }
}
exit 0
