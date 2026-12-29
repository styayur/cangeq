#requires -Version 5.1
# Deliberately standalone. No setup module, profile, session, state or package discovery.
[CmdletBinding(PositionalBinding=$false)]
param(
    [string]$Project,
    [string]$TargetVersion,
    [string[]]$RequiredFile = @(),
    [string]$RecoveryCopy,
    [switch]$Completed,
    [switch]$Offline,
    [switch]$Online,
    [string]$Repository,
    [string]$OutputPath,
    [switch]$Json
)

. (Join-Path $PSScriptRoot '../src/Whinset/00-Access.ps1')
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-LocalPath([string]$Path) {
    # Reject device names, UNC, ADS, traversal and Windows path aliases before any I/O.
    if ($Path -notmatch '\A[A-Za-z]:[\\/].+' -or $Path.Substring(3) -match '[:*?"<>|\x00-\x1f]') {
        throw 'InvalidPath'
    }
    foreach ($part in ($Path.Substring(3) -split '[\\/]')) {
        if (!$part -or $part -match '[ .]$|^(CON|PRN|AUX|NUL|COM[1-9¹²³]|LPT[1-9¹²³])(\.|$)') {
            throw 'InvalidPath'
        }
    }
    Assert-CangeqAccess $Path
    [IO.Path]::GetFullPath($Path)
}

function Assert-LocalDirectory([string]$Path) {
    $drive = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($Path))
    if ($drive.DriveType -notin 'Fixed','Removable','Ram' -or !$drive.IsReady) { throw 'VolumeUnavailable' }
    $current = $drive.Name
    foreach ($part in ($Path.Substring(3) -split '\\')) {
        if (!$part) { continue }
        $current = [IO.Path]::Combine($current, $part)
        $attributes = [IO.File]::GetAttributes($current)
        if ($attributes -band 0x541400) { throw 'ReparsePoint' }
        if (!($attributes -band [IO.FileAttributes]::Directory)) { throw 'NotDirectory' }
    }
}

function Assert-SourceBoundary([string]$Root, $Evidence) {
    Assert-LocalDirectory $Root
    $metadata = "$Root\.git"
    $attrs = [IO.File]::GetAttributes($metadata)
    if ($attrs -band [IO.FileAttributes]::ReparsePoint) { throw 'ReparsePoint' }
    if (!($attrs -band [IO.FileAttributes]::Directory)) {
        # Never open the gitdir indicated by a linked checkout or submodule.
        if ([IO.FileInfo]::new($metadata).Length -lt 4096) {
            $Evidence.SharedHistory = [IO.File]::ReadAllText($metadata) -match '^gitdir: .+[\\/]worktrees[\\/]'
        }
        throw 'ExternalGitDirectory'
    }

    # Git should not see junctions, alternates, nested repositories or a custom work tree.
    $queue = [Collections.Generic.Stack[string]]::new()
    $queue.Push($Root)
    $entries = 0
    while ($queue.Count) {
        foreach ($entry in [IO.DirectoryInfo]::new($queue.Pop()).EnumerateFileSystemInfos()) {
            if (++$entries -gt 50000) { throw 'ScopeLimit' }
            if ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'ReparsePoint' }
            if ($entry.Attributes -band 0x441000) { throw 'OfflinePlaceholder' }
            if ($entry.Name -eq '.git' -and $entry.FullName -ne $metadata) { throw 'NestedRepository' }
            if ($entry.FullName -eq "$metadata\worktrees") { $Evidence.SharedHistory = $true }
            if ($entry.Attributes -band [IO.FileAttributes]::Directory) { $queue.Push($entry.FullName) }
        }
    }
    foreach ($file in 'commondir','config.worktree','objects\info\alternates','objects\info\http-alternates','info\grafts','shallow') {
        if ([IO.File]::Exists("$metadata\$file")) { throw 'NonStandaloneHistory' }
    }

    # Only accept ordinary clone settings. Reject includes, custom filters and malformed
    # multiline config *before* starting Git. Never return settings or remote URLs.
    $config = "$metadata\config"
    if ([IO.FileInfo]::new($config).Length -gt 1MB) { throw 'UnsupportedGitConfig' }
    foreach ($line in [IO.File]::ReadAllLines($config)) {
        $item = $line.Trim()
        if ($item -match '\\$') { throw 'UnsupportedGitConfig' }
        if (!$item -or $item -match '^[;#]') { continue }
        if ($item -match '^\[(core|remote|branch|user|push|pull|fetch|init|credential|gui|merge|rebase|gc|maintenance|lfs)( "[^"\\]+")?\]$') {
            continue
        }
        if ($item -notmatch '^[a-z][\w-]*\s*=' -or
            $item -match '^(worktree|fsmonitor|hooksPath|attributesfile|excludesfile|sparsecheckout|sparsecheckoutcone|partialclonefilter|promisor|alternaterefscommand|sshcommand|gitproxy)\s*=' -or
            ($item -match '^bare\s*=' -and $item -notmatch '^bare\s*=\s*false$')) {
            throw 'UnsupportedGitConfig'
        }
    }
}

function Invoke-ReadOnlyGit([string]$Root, [string[]]$Arguments, [switch]$AllowNoMatch, [string]$InputText, [string]$GitDir = "$Root\.git") {
    # Use built-ins only. Arguments are constants, validated ref names or object IDs.
    # No credentials, managed filters, optional index updates or implicit network fetches.
    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $gitPath
    $start.WorkingDirectory = [IO.Path]::GetDirectoryName($gitPath)
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.RedirectStandardInput = $true
    $start.StandardOutputEncoding = [Text.UTF8Encoding]::new($false, $true)
    foreach ($key in @($start.EnvironmentVariables.Keys)) {
        if ($key -like 'GIT_*') { $start.EnvironmentVariables.Remove($key) }
    }
    $start.EnvironmentVariables['GIT_CONFIG_NOSYSTEM'] = '1'
    $start.EnvironmentVariables['GIT_CONFIG_GLOBAL'] = 'NUL'
    $start.EnvironmentVariables['GIT_ATTR_NOSYSTEM'] = '1'
    $start.EnvironmentVariables['GIT_TERMINAL_PROMPT'] = '0'
    $start.EnvironmentVariables['GIT_NO_REPLACE_OBJECTS'] = '1'
    $start.EnvironmentVariables['GIT_ALLOW_PROTOCOL'] = 'none'
    $start.Arguments = '--no-pager --no-optional-locks --no-lazy-fetch ' +
        ('--git-dir="{1}" --work-tree="{0}" ' -f $Root,$GitDir) +
        '-c core.hooksPath=NUL -c core.fsmonitor=false -c core.untrackedCache=false ' +
        '-c core.attributesFile= -c core.excludesFile= -c maintenance.auto=false ' +
        '-c gc.auto=0 -c status.submoduleSummary=false ' + ($Arguments -join ' ')
    $process = [Diagnostics.Process]::Start($start)
    try {
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        if ($InputText) {
            $inputBytes = [Text.Encoding]::UTF8.GetBytes($InputText)
            $process.StandardInput.BaseStream.Write($inputBytes, 0, $inputBytes.Length)
        }
        $process.StandardInput.Close()
        if (!$process.WaitForExit(30000)) { $process.Kill(); throw 'GitTimeout' }
        if ($stderr.Result -or ($process.ExitCode -ne 0 -and !($AllowNoMatch -and $process.ExitCode -eq 1))) {
            throw 'GitReadFailed'
        }
        $stdout.Result.TrimEnd([char[]]"`r`n")
    } finally { $process.Dispose() }
}

function Get-GitEntries([string]$Root, [string]$Commit) {
    $list = Invoke-ReadOnlyGit $Root @('ls-tree','-rz','--full-tree',$Commit)
    $files = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
    foreach ($line in $list.Split([char]0)) {
        if (!$line) { continue }
        if ($line -match '^160000 ') { throw 'SubmoduleUnverified' }
        if ($line -cnotmatch '\A100(?:644|755) blob ([0-9a-f]{40})\t([^\x00-\x1f]+)\z') {
            throw 'UnsupportedTreeEntry'
        }
        $files.Add($Matches[2], $Matches[1])
    }
    if (!$files.Count) { throw 'EmptyTree' }
    $files
}

function Test-SourceArchive([byte[]]$Bytes, $Files, $CrLf) {
    # The ZIP never leaves memory. Compare each Git blob ID, including the blob header.
    Add-Type -AssemblyName System.IO.Compression
    $stream = [IO.MemoryStream]::new($Bytes, $false)
    $zip = [IO.Compression.ZipArchive]::new($stream, [IO.Compression.ZipArchiveMode]::Read)
    $sha = [Security.Cryptography.SHA1]::Create()
    $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $buffer = [byte[]]::new(65536)
    $prefix = $null
    $total = 0L
    try {
        foreach ($entry in $zip.Entries) {
            if ($entry.FullName -cnotmatch '\A([^/]+)/([^\x00-\x1f]*)\z') { return $false }
            if (!$prefix) { $prefix = $Matches[1] }
            if ($prefix -cne $Matches[1]) { return $false }
            $path = $Matches[2]
            if (!$path -or $path.EndsWith('/')) { continue }
            if (!$Files.ContainsKey($path) -or !$seen.Add($path)) { return $false }
            $size = $entry.Length
            if ($size -lt 0 -or $size -gt (128MB - $total)) { return $false }
            $total += $size
            $header = [Text.Encoding]::ASCII.GetBytes("blob $size`0")
            $sha.Initialize()
            [void]$sha.TransformBlock($header, 0, $header.Length, $header, 0)
            $reader = $entry.Open()
            try {
                while (($read = $reader.Read($buffer, 0, $buffer.Length)) -gt 0) {
                    $size -= $read
                    if ($size -lt 0) { return $false }
                    [void]$sha.TransformBlock($buffer, 0, $read, $buffer, 0)
                }
            } finally { $reader.Dispose() }
            [void]$sha.TransformFinalBlock($buffer, 0, 0)
            if ($size -ne 0) { return $false }
            if ([BitConverter]::ToString($sha.Hash).Replace('-','') -eq $Files[$path]) { continue }
            # GitHub applies the checkout EOL attribute to some archives. Only undo
            # that conversion on explicitly marked text files and verify again.
            if (!$CrLf.Contains($path) -or $entry.Length -gt 4MB) { return $false }
            $latin1 = [Text.Encoding]::GetEncoding(28591)
            $reader = [IO.StreamReader]::new($entry.Open(), $latin1, $false)
            try { $text = $reader.ReadToEnd().Replace("`r`n","`n") } finally { $reader.Dispose() }
            $bytesToHash = $latin1.GetBytes("blob $($text.Length)`0$text")
            $sha.Initialize()
            if ([BitConverter]::ToString($sha.ComputeHash($bytesToHash)).Replace('-','') -ne $Files[$path]) { return $false }
        }
        $seen.Count -eq $Files.Count
    } finally {
        $sha.Dispose()
        $zip.Dispose()
        $stream.Dispose()
    }
}

function Test-PublicSource([string]$Name, [string]$Commit, $Files, $CrLf) {
    # Only an explicitly supplied public identity and the resolved SHA leave this process.
    # Never trust origin, Git credential helpers, redirects or inherited authentication.
    Add-Type -AssemblyName System.Net.Http
    $handler = [Net.Http.HttpClientHandler]::new()
    $handler.AllowAutoRedirect = $false
    $handler.UseDefaultCredentials = $false
    $handler.UseCookies = $false
    $client = [Net.Http.HttpClient]::new($handler)
    try {
        $client.Timeout = [TimeSpan]::FromSeconds(45)
        $client.MaxResponseContentBufferSize = 64MB
        $bytes = $client.GetByteArrayAsync("https://codeload.github.com/$Name/zip/$Commit").GetAwaiter().GetResult()
        Test-SourceArchive $bytes $Files $CrLf
    } finally { $client.Dispose() }
}

function Get-CopyEvidence([string]$Source, [string]$Copy, [string]$Commit) {
    $check = [ordered]@{ Media = 'Unknown'; ContainsCommit = $null; SharedHistory = $false; Issue = $null }
    try {
        Assert-LocalDirectory $Copy
        if ($Source[0] -eq $Copy[0]) { $check.Media = 'SameDisk' }
        elseif (Get-Command Get-Partition -ErrorAction SilentlyContinue) {
            $first = Get-Partition -DriveLetter $Source[0] -ErrorAction Stop
            $second = Get-Partition -DriveLetter $Copy[0] -ErrorAction Stop
            if ($first.DiskNumber -eq $second.DiskNumber) { $check.Media = 'SameDisk' }
            else { $check.Media = 'DifferentDisk' }
        }
        $check.SharedHistory = $Source -eq $Copy
        if ($check.SharedHistory) { throw 'SameDirectory' }
        Assert-SourceBoundary $Copy $check
        $check.ContainsCommit = (Invoke-ReadOnlyGit $Copy @('rev-parse','--verify',"$Commit^{commit}")) -eq $Commit
    } catch {
        $check.Issue = Get-InspectionIssue $_
    }
    $check
}

function Get-InspectionIssue($Record) {
    # Do not relay paths, stderr or raw exceptions from repositories.
    if ($Record.Exception -is [Management.Automation.RuntimeException] -and
        $Record.Exception.Message -cmatch '^[A-Z][a-zA-Z]{2,48}$') { return $Record.Exception.Message }
    $cause = $Record.Exception.GetBaseException()
    if ($cause -is [UnauthorizedAccessException]) { return 'AccessDenied' }
    if ($cause -is [IO.FileNotFoundException] -or $cause -is [IO.DirectoryNotFoundException]) { return 'PathMissing' }
    'InspectionFailed'
}

function Get-SourceInspection {
    $issues = [Collections.Generic.List[string]]::new()
    $evidence = [ordered]@{
        HeadCommit = $null; TargetCommit = $null; HeadTree = $null; TargetTree = $null
        HeadOnlyCommits = $null; TargetOnlyCommits = $null; SharedHistory = $false
        Staged = $null; Unstaged = $null; Untracked = $null; IgnoredEntries = $null
        MissingRequired = $null; Copy = $null; Remote = 'Offline'
    }
    $status = 'Undetermined'
    try {
        Assert-SourceBoundary $Project $evidence
        if ($evidence.SharedHistory) { $issues.Add('SharedHistory') }
        $gitPath = $null
        foreach ($folder in $env:Path.Split(';')) {
            try {
                $candidate=Get-LocalPath ($folder.Trim('"').TrimEnd('\')+'\git.exe')
                Assert-LocalDirectory ([IO.Path]::GetDirectoryName($candidate))
                if (([int][IO.File]::GetAttributes($candidate) -band 0x541410) -eq 0) { $gitPath=$candidate;break }
            } catch { continue }
        }
        if (!$gitPath) { throw 'GitUnavailable' }
        foreach ($dir in $Project,$RecoveryCopy) {
            if ($dir -and $gitPath.StartsWith("$dir\", [StringComparison]::OrdinalIgnoreCase)) { throw 'UnsafeGitExecutable' }
        }
        $evidence.MissingRequired = 0
        foreach ($file in $RequiredFile) {
            if (![IO.File]::Exists("$Project\$file")) { $evidence.MissingRequired++ }
        }
        if ($evidence.MissingRequired) { $issues.Add('RequiredFileMissing') }
        $statusArgs = @('status','--porcelain=v1','-z','--no-renames','--ignore-submodules=all','--untracked-files=all','--ignored=matching')
        $changes = Invoke-ReadOnlyGit $Project $statusArgs
        $evidence.Staged = $evidence.Unstaged = $evidence.Untracked = $evidence.IgnoredEntries = 0
        foreach ($change in $changes.Split([char]0)) {
            if (!$change) { continue }
            if ($change.StartsWith('?? ')) { $evidence.Untracked++; continue }
            if ($change.StartsWith('!! ')) { $evidence.IgnoredEntries++; continue }
            if ($change[0] -ne ' ') { $evidence.Staged++ }
            if ($change[1] -ne ' ') { $evidence.Unstaged++ }
        }
        if ($evidence.IgnoredEntries) { $issues.Add('ReviewIgnoredEntries') }
        $changed = $evidence.Staged -or $evidence.Unstaged -or $evidence.Untracked
        if ($changed) { $status = 'PendingDelta' }

        $index = Invoke-ReadOnlyGit $Project @('ls-files','-vz','--stage')
        foreach ($row in $index.Split([char]0)) {
            if ($row -and $row -cnotmatch '^H 100(644|755) ') { throw 'UnsupportedOrHiddenIndexEntry' }
        }
        $evidence.HeadCommit = Invoke-ReadOnlyGit $Project @('rev-parse','--verify','HEAD^{commit}')
        $evidence.TargetCommit = Invoke-ReadOnlyGit $Project @('rev-parse','--verify','--end-of-options',"$TargetVersion^{commit}")
        $headId = $evidence.HeadCommit
        $targetId = $evidence.TargetCommit
        if ($headId -cnotmatch '^[0-9a-f]{40}$' -or $targetId -cnotmatch '^[0-9a-f]{40}$') { throw 'UnsupportedObjectId' }
        $evidence.HeadTree = Invoke-ReadOnlyGit $Project @('rev-parse',"$headId^{tree}")
        $evidence.TargetTree = Invoke-ReadOnlyGit $Project @('rev-parse',"$targetId^{tree}")
        $evidence.HeadOnlyCommits = [int](Invoke-ReadOnlyGit $Project @('rev-list','--count',"$targetId..$headId"))
        $evidence.TargetOnlyCommits = [int](Invoke-ReadOnlyGit $Project @('rev-list','--count',"$headId..$targetId"))
        if ($evidence.HeadTree -ne $evidence.TargetTree -and $evidence.HeadOnlyCommits) {
            if ($evidence.TargetOnlyCommits) { $issues.Add('DivergedTrees') }
            else { $status = 'PendingDelta' }
        }
        if ($RecoveryCopy) { $evidence.Copy = Get-CopyEvidence $Project $RecoveryCopy $targetId }
        $files = Get-GitEntries $Project $targetId
        foreach ($file in $RequiredFile) {
            if (!$files.ContainsKey($file.Replace('\','/'))) {
                $issues.Add('RequiredFileOutsideTarget')
                break
            }
        }
        $pointers = Invoke-ReadOnlyGit $Project @('grep','--no-textconv','-lz','-e','"^version https://git-lfs.github.com/spec/v1$"',$targetId,$headId,'--') -AllowNoMatch
        if ($pointers) { $issues.Add('LfsContentUnverified') }

        if ($Online) {
            $evidence.Remote = 'Unverified'
            try {
                $crlf = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
                $paths = ($files.Keys -join [char]0) + [char]0
                $attributes = Invoke-ReadOnlyGit $Project @('check-attr',"--source=$targetId",'-z','--stdin','text','eol') -InputText $paths
                $fields = $attributes.Split([char]0)
                for ($i = 0; $i -lt $fields.Count - 1; $i += 6) {
                    if ($fields[$i+2] -eq 'set' -and $fields[$i+5] -eq 'crlf') {
                        [void]$crlf.Add($fields[$i])
                    }
                }
                if (Test-PublicSource $Repository $targetId $files $crlf) { $evidence.Remote = 'ArchiveVerified' }
                else { $issues.Add('ArchiveMismatch') }
            } catch { $issues.Add('ArchiveUnavailable') }
        }
        if ((Invoke-ReadOnlyGit $Project @('rev-parse','--verify','HEAD^{commit}')) -ne $headId) {
            throw 'HeadChanged'
        }
        if (!$issues.Count -and $status -ne 'PendingDelta') {
            # The archive request can outlive an editor save or a ref update. A
            # clean HEAD alone says nothing about uncommitted work or the target.
            if ($Online -or $Completed) {
                if ((Invoke-ReadOnlyGit $Project @('rev-parse','--verify','--end-of-options',"$TargetVersion^{commit}")) -cne $targetId) {
                    throw 'TargetChanged'
                }
                if ((Invoke-ReadOnlyGit $Project $statusArgs) -cne $changes -or
                    (Invoke-ReadOnlyGit $Project @('ls-files','-vz','--stage')) -cne $index) {
                    throw 'WorktreeChanged'
                }
            }
            if ($Completed -and ($evidence.Remote -eq 'ArchiveVerified' -or $TargetVersion -cmatch '^refs/remotes/')) {
                $status = 'Completed'
            } elseif ($evidence.Remote -eq 'ArchiveVerified') {
                $status = 'RemoteRecoverable'
            } else { $issues.Add('RemoteNotVerified') }
        }
    } catch {
        $issues.Add((Get-InspectionIssue $_))
    }
    [ordered]@{
        Command = 'source-preflight'; SchemaVersion = 1; Ok = $true; ExitCode = 0
        Project = $Project; TargetVersion = $TargetVersion; Repository = $Repository
        CompletedRequested = [bool]$Completed; Status = $status; Issues = $issues.ToArray()
        Evidence = $evidence
    }
}

if ($MyInvocation.InvocationName -eq '.') { return }
try {
    if ($TargetVersion -cnotmatch '\A[A-Za-z0-9_][A-Za-z0-9._/-]{0,254}\z' -or $TargetVersion -match '\.\.|//|[/.]$') {
        throw 'InvalidTargetVersion'
    }
    if ($Online -and ($Offline -or $Repository -cnotmatch '\A[A-Za-z0-9][A-Za-z0-9-]{0,38}/[A-Za-z0-9_][A-Za-z0-9._-]{0,99}\z')) {
        throw 'InvalidOnlineRequest'
    }
    if (!$Online -and $Repository) { throw 'ExplicitOnlineRequired' }
    $Project = Get-LocalPath $Project.TrimEnd([char[]]'\/')
    if ($RecoveryCopy) { $RecoveryCopy = Get-LocalPath $RecoveryCopy.TrimEnd([char[]]'\/') }
    foreach ($file in $RequiredFile) {
        if (!$file -or $file -match '(^|[\\/])\.git([\\/]|$)') { throw 'InvalidRequiredFile' }
        $null = Get-LocalPath "$Project\$file"
    }
    if ($OutputPath) {
        $OutputPath = Get-LocalPath $OutputPath
        if ([IO.Path]::GetExtension($OutputPath) -ne '.json' -or $OutputPath -match '\\\.git\\') { throw 'InvalidReportPath' }
        # An 8.3 alias can put an apparently external output folder inside
        # the project. Require long directory names for report destinations.
        foreach ($dir in $Project,$RecoveryCopy,[IO.Path]::GetDirectoryName($OutputPath)) {
            if ($dir -match '~[0-9]+(?:\.[^\\]{1,3})?(?:\\|$)') { throw 'ShortPathAlias' }
        }
        foreach ($dir in $Project,$RecoveryCopy) {
            if ($dir -and ($OutputPath -eq $dir -or $OutputPath.StartsWith("$dir\", [StringComparison]::OrdinalIgnoreCase))) {
                throw 'ReportInsideProject'
            }
        }
        Assert-LocalDirectory ([IO.Path]::GetDirectoryName($OutputPath))
    }

    $document = Get-SourceInspection | ConvertTo-Json -Depth 6 -Compress
    if ($OutputPath) {
        Assert-LocalDirectory ([IO.Path]::GetDirectoryName($OutputPath))
        $bytes = [Text.UTF8Encoding]::new($false).GetBytes($document)
        $stream = [IO.File]::Open($OutputPath, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
        try { $stream.Write($bytes, 0, $bytes.Length) } finally { $stream.Dispose() }
    }
    $document
    exit 0
} catch {
    [ordered]@{ Command='source-preflight'; Ok=$false; ExitCode=2; Error='Invalid request or report destination' } |
        ConvertTo-Json -Compress
    exit 2
}
