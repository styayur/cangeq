#requires -Version 5.1
# Project identities are explicit or local to one validated common Git directory.
# Never derive a network destination from a repository's config or a task name.
function Get-StewardItem($Object,[string]$Key,$Default = $null) {
    if ($Object -and $Object.PSObject.Properties[$Key]) { return $Object.$Key }
    $Default
}

function Get-StewardProjectRoots($Entries) {
    foreach ($entry in $Entries) {
        [string]$entry.Path
        if (Get-StewardItem $entry RecoveryCopy) { [string]$entry.RecoveryCopy }
    }
}

function Find-StewardProject([string]$Root,$Gaps) {
    $stack = [Collections.Generic.Stack[IO.DirectoryInfo]]::new()
    $stack.Push([IO.DirectoryInfo]::new($Root))
    $count = $found = 0
    while ($stack.Count) {
        $dir = $stack.Pop()
        try {
            # A denied or hidden .git must not turn into a recursive walk of metadata.
            $children = [Collections.Generic.List[IO.DirectoryInfo]]::new()
            $marker = $false
            foreach ($item in $dir.EnumerateFileSystemInfos()) {
                if (++$count -gt 50000) { $Gaps.Add('DiscoveryLimit'); return }
                if ($item.Name -eq '.git') { $marker = $true; break }
                if ($item.Attributes -band 0x541400) { $Gaps.Add('LinkOrOfflineSkipped'); continue }
                if ($item -is [IO.DirectoryInfo]) { $children.Add($item) }
            }
            if ($marker) {
                if (++$found -gt 1024) { $Gaps.Add('ProjectLimit'); return }
                [pscustomobject]@{Path=$dir.FullName;TargetVersion='refs/remotes/origin/main'}
            } else {
                foreach ($child in $children) {
                    if ($child.Name -in 'sessions','archived_sessions') { $Gaps.Add('SessionsSkipped'); continue }
                    $stack.Push($child)
                }
            }
        } catch { $Gaps.Add('DiscoveryIncomplete') }
    }
}

function Read-StewardGitMarker([string]$File) {
    if ([IO.FileInfo]::new($File).Length -gt 4096) { throw 'MarkerTooLarge' }
    [IO.File]::ReadAllText($File).TrimEnd([char[]]"`r`n").Replace('/','\')
}

function Get-StewardGitContext([string]$Root, $Authorized, $Evidence) {
    $gitDir = "$Root\.git"
    if ([IO.File]::GetAttributes($gitDir) -band 0x541400) { throw 'LinkOrOffline' }
    $common = $Root
    if ([IO.File]::Exists($gitDir)) {
        # Follow only the normal, reciprocal Git layout with BOTH checkouts
        # already selected. No probing of arbitrary gitdir or commondir targets.
        $Evidence.SharedHistory = $true
        $marker = Read-StewardGitMarker $gitDir
        if ($marker -match '~[0-9]' -or $marker -notmatch '\Agitdir: ([a-z]:\\.+)\\\.git\\worktrees\\([^\\]+)\z') { throw 'ExternalGitDirectory' }
        $common = Get-LocalPath $Matches[1]
        if ($common -notin $Authorized -or $common -eq $Root) { throw 'MainWorktreeRequired' }
        $gitDir = Get-LocalPath $marker.Substring(8)
        if ($gitDir -ne $marker.Substring(8)) { throw 'ExternalGitDirectory' }
        # Walk the linked tree first. Do not trust a worktree with nested
        # metadata, offline files or directory redirects.
        $queue = [Collections.Generic.Stack[string]]::new()
        $queue.Push($Root)
        $n = 0
        while ($queue.Count) {
            foreach ($f in [IO.DirectoryInfo]::new($queue.Pop()).EnumerateFileSystemInfos()) {
                if (++$n -gt 50000) { throw 'ScopeLimit' }
                if ($f.Attributes -band 0x541400) { throw 'LinkOrOffline' }
                if ($f.Name -eq '.git' -and $f.FullName -ne "$Root\.git") { throw 'NestedRepository' }
                if ($f -is [IO.DirectoryInfo]) { $queue.Push($f.FullName) }
            }
        }
    }
    $null = Resolve-StewardPath -Path $common -Directory
    Assert-SourceBoundary $common $Evidence
    if ($common -ne $Root) {
        if ((Read-StewardGitMarker "$gitDir\commondir") -cne '..\..' -or
            (Read-StewardGitMarker "$gitDir\gitdir") -ne "$Root\.git" -or
            [IO.File]::Exists("$gitDir\config.worktree")) { throw 'UnboundWorktree' }
    }
    [pscustomobject]@{History="$common\.git";GitDir=$gitDir}
}

function Invoke-StewardArchive([string]$Repository,[string]$Commit,$Files,$CrLf) {
    Test-PublicSource $Repository $Commit $Files $CrLf
}

function Get-StewardPublicRef([string]$Repository,[string]$PublicRef,[string]$Commit) {
    # Ref names are disclosed only when explicitly present in the allow-list.
    Add-Type -AssemblyName System.Net.Http
    $handler = [Net.Http.HttpClientHandler]::new()
    $handler.AllowAutoRedirect = $false
    $handler.UseDefaultCredentials = $false
    $handler.UseCookies = $false
    $client = [Net.Http.HttpClient]::new($handler)
    try {
        $client.Timeout = [TimeSpan]::FromSeconds(15)
        $client.MaxResponseContentBufferSize = 128KB
        $client.DefaultRequestHeaders.UserAgent.ParseAdd('cangeq')
        $reply = $client.GetAsync("https://api.github.com/repos/$Repository/git/ref/$PublicRef").GetAwaiter().GetResult()
        try {
            if ([int]$reply.StatusCode -in 403,429) { return 'RateLimited' }
            if (!$reply.IsSuccessStatusCode) { return 'Unavailable' }
            $body = $reply.Content.ReadAsStringAsync().GetAwaiter().GetResult() | ConvertFrom-Json
            if ($body.ref -cne "refs/$PublicRef" -or $body.object.type -cne 'commit') { return 'Unresolved' }
            if ($body.object.sha -ceq $Commit) { return 'Matched' }
            'Changed'
        } finally { $reply.Dispose() }
    } catch { 'Unavailable' } finally { $client.Dispose() }
}

function Get-StewardLfsEvidence($Context, $Files, [string]$Root, [string]$MatchesText) {
    # A local LFS object, even with a verified digest, is no proof of remote availability.
    $remaining = 64MB
    $n = 0
    foreach ($row in $MatchesText.Split([char]0)) {
        if (!$row) { continue }
        if (++$n -gt 16) { [pscustomobject]@{Path=$null;LocalObject='Limit'}; return }
        $name = $row.Substring($row.IndexOf(':') + 1)
        $result = 'Unknown'
        if ($Files.ContainsKey($name)) {
            $blob = $Files[$name]
            $size = [long](Invoke-ReadOnlyGit $Root @('cat-file','-s',$blob) -GitDir $Context.GitDir)
            if ($size -le 1024) {
                $pointer = Invoke-ReadOnlyGit $Root @('cat-file','blob',$blob) -GitDir $Context.GitDir
                if ($pointer -cmatch '(?m)^oid sha256:([0-9a-f]{64})\r?$') {
                    $oid = $Matches[1]
                    $path = "$($Context.History)\lfs\objects\$($oid.Substring(0,2))\$($oid.Substring(2,2))\$oid"
                    $result = 'MissingOrInaccessible'
                    if ([IO.File]::Exists($path)) {
                        $result = 'Limit'
                        $remaining -= [IO.FileInfo]::new($path).Length
                        if ($remaining -ge 0) {
                            $result = 'Mismatch'
                            if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -eq $oid) { $result = 'Matched' }
                        }
                    }
                }
            }
        }
        [pscustomobject]@{Path=$name;LocalObject=$result}
    }
}

function Get-StewardRemoteEvidence($Entry, $Evidence, $Context, $Files, $Budget, $Issues) {
    # Read consent directly. A PowerShell function returning a singleton array
    # would enumerate it and silently turn [true] into a scalar authorization.
    $public = $false
    if ($Entry.PSObject.Properties['Public']) { $public = $Entry.Public }
    $repo = [string](Get-StewardItem $Entry Repository)
    $ref = [string](Get-StewardItem $Entry PublicRef)
    if ($public -isnot [bool] -or !$public -or $repo -cnotmatch '\A[A-Za-z0-9][A-Za-z0-9-]{0,38}/[A-Za-z0-9_][A-Za-z0-9._-]{0,99}\z') {
        $Issues.Add('PublicConsentRequired')
        return
    }
    $sha = $Evidence.TargetCommit
    # Consent is per target. Cache successful comparisons for this invocation
    # only. Distinguish case-sensitive refs and different local trees.
    $key = "$repo|$ref|$sha|$($Evidence.TargetTree)"
    if ($Budget.Verified.ContainsKey($key)) {
        $Evidence.Reference = $Budget.Verified[$key]
        $Evidence.Remote = 'ArchiveVerified'
        $Budget.Reused++
        return
    }
    if ($ref) {
        if ($ref -cnotmatch '\A(heads|tags)/[A-Za-z0-9_][A-Za-z0-9._/-]{0,240}\z' -or $ref -match '\.\.|//|[/.]$') {
            throw 'InvalidPublicRef'
        }
        if ($Budget.Refs -le 0) { $Issues.Add('RequestLimit'); return }
        $Budget.Refs--
        $Evidence.Reference = Get-StewardPublicRef $repo $ref $sha
        if ($Evidence.Reference -ne 'Matched') { $Issues.Add('PublicRef' + $Evidence.Reference); return }
    }
    if ($Budget.Archives -le 0) { $Issues.Add('RequestLimit'); return }
    $Budget.Archives--
    $Evidence.Remote = 'Unverified'
    try {
        $crlf = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        $paths = ($Files.Keys -join [char]0) + [char]0
        $text = Invoke-ReadOnlyGit $Entry.Path @('check-attr',"--source=$sha",'-z','--stdin','text','eol') -InputText $paths -GitDir $Context.GitDir
        $fields = $text.Split([char]0)
        for ($i = 0; $i -lt $fields.Count - 1; $i += 6) {
            if ($fields[$i+2] -eq 'set' -and $fields[$i+5] -eq 'crlf') { [void]$crlf.Add($fields[$i]) }
        }
        if (Invoke-StewardArchive $repo $sha $Files $crlf) {
            $Evidence.Remote = 'ArchiveVerified'
            $Budget.Verified[$key]=[string]$Evidence.Reference
        }
        else { $Issues.Add('ArchiveMismatch') }
    } catch { $Issues.Add('ArchiveUnavailable') }
}

function Get-StewardBranchEvidence($Root, $Context, $Evidence, $Issues) {
    $refs = Invoke-ReadOnlyGit $Root @('for-each-ref','--count=34','--format=%(objectname)%09%(tree)%09%(refname)','refs/heads','refs/stash') -GitDir $Context.GitDir
    $Evidence.Stash = [IO.File]::Exists("$($Context.History)\logs\refs\stash")
    $n = 0
    $Evidence.Branches = @(
        foreach ($line in $refs.Split([char]10)) {
            if (!$line) { continue }
            $parts = $line.TrimEnd([char]13).Split([char]9)
            if ($parts.Count -ne 3 -or $parts[0] -cnotmatch '^[0-9a-f]{40}$') { throw 'UnexpectedRef' }
            if ($parts[2] -eq 'refs/stash') { $Evidence.Stash = $true; continue }
            if (++$n -gt 32) { $Issues.Add('BranchLimit'); break }
            $relation = 'SameTree'
            if ($parts[1] -cne $Evidence.TargetTree) {
                $new = Invoke-ReadOnlyGit $Root @('rev-list','--max-count=1',$parts[0],'--not',$Evidence.TargetCommit) -GitDir $Context.GitDir
                $relation = if ($new) { 'ReviewDelta' } else { 'Ancestor' }
            }
            [pscustomobject]@{Name=$parts[2];Commit=$parts[0];Relation=$relation}
        }
    )
    if ($Evidence.Stash) { $Issues.Add('ReviewStash') }
    $refs
}

function Get-StewardRebuildReceipt($Entry,$Commit) {
    $receipt = Get-StewardItem $Entry Rebuild
    if (!$receipt) { return 'NotRun' }
    if ((Get-StewardItem $receipt Commit) -cne $Commit) { return 'DifferentCommit' }
    if ((Get-StewardItem $receipt Result) -notin 'Passed','Failed' -or
        !(Get-StewardItem $receipt CheckedUtc) -or !(Get-StewardItem $receipt Evidence)) { return 'Incomplete' }
    # A user attestation does not promote the archive or authorize any operation.
    [pscustomobject]@{Source='UserReported';Commit=$Commit;Result=$receipt.Result;CheckedUtc=$receipt.CheckedUtc;Evidence=$receipt.Evidence}
}

function Get-StewardGitExecutable([string[]]$Excluded) {
    # Reject untrusted or unavailable search locations before probing for Git.
    foreach ($part in ($env:Path -split ';')) {
        $folder = $part.Trim().Trim('"').TrimEnd('\','/')
        if ($folder -notmatch '\A[A-Z]:[\\/].+') { continue }
        try { return Resolve-StewardPath "$folder\git.exe" -Outside $Excluded }
        catch { continue }
    }
}

function Get-StewardTarget($Entry, $Authorized, $Budget, [bool]$Online, [bool]$Discover) {
    $issues = [Collections.Generic.List[string]]::new()
    $path = [string]$Entry.Path
    $target = [string](Get-StewardItem $Entry TargetVersion 'refs/remotes/origin/main')
    $repo = [string](Get-StewardItem $Entry Repository)
    $completed = $false
    if ($Entry.PSObject.Properties['Completed']) { $completed = $Entry.Completed }
    $copy = [string](Get-StewardItem $Entry RecoveryCopy)
    $required = @(Get-StewardItem $Entry RequiredFile | Where-Object { $null -ne $_ })
    $e = [ordered]@{
        AtUtc=[DateTime]::UtcNow.ToString('o'); HeadCommit=$null; TargetCommit=$null; HeadTree=$null; TargetTree=$null
        Detached=$null; Branches=$null; Stash=$null; SharedHistory=$false; Changes=$null
        LockFiles=$null; MissingRequired=$null; Lfs=$null; Remote='Offline'; Reference='NotChecked'
        HistoryIntegrity='NotChecked'; Copy=$null; Rebuild='NotRun'; TreeEquivalent=$null
    }
    $history = $null
    $status = 'Undetermined'
    try {
        if ($Budget.Timer.Elapsed.TotalSeconds -gt 300) { throw 'BatchTimeout' }
        $path = Resolve-StewardPath $path -Directory
        $ctx = Get-StewardGitContext $path $Authorized $e
        $history = $ctx.History
        if ($repo -and $repo -cnotmatch '\A[A-Za-z0-9][A-Za-z0-9-]{0,38}/[A-Za-z0-9_][A-Za-z0-9._-]{0,99}\z') { throw 'InvalidRepository' }
        if ($completed -isnot [bool]) { throw 'InvalidCompletionFlag' }
        if ($target -cnotmatch '\A[A-Za-z0-9_][A-Za-z0-9._/-]{0,254}\z' -or $target -match '\.\.|//|[/.]$') { throw 'InvalidTargetVersion' }
        if ($Discover) { $issues.Add('InspectionRequired') }
        else {
            if (!$gitPath) { throw 'GitUnavailable' }
            if (![IO.File]::Exists("$($ctx.GitDir)\index")) { $issues.Add('IndexMissing') }
            $statusArgs = @('status','--porcelain=v1','-z','--no-renames','--ignore-submodules=all','--untracked-files=all','--ignored=matching')
            $changes = Invoke-ReadOnlyGit $path $statusArgs -GitDir $ctx.GitDir
            $e.Changes = @(
                foreach ($line in $changes.Split([char]0)) {
                    if (!$line) { continue }
                    if ($line.StartsWith('!! ')) {
                        if (!$issues.Contains('ReviewIgnoredEntries')) { $issues.Add('ReviewIgnoredEntries') }
                    } else { $status = 'PendingDelta' }
                    [pscustomobject]@{Code=$line.Substring(0,2);Path=$line.Substring(3)}
                }
            )
            $index = Invoke-ReadOnlyGit $path @('ls-files','-vz','--stage') -GitDir $ctx.GitDir
            foreach ($line in $index.Split([char]0)) {
                if ($line -match '^. 160000 ') { $issues.Add('SubmoduleUnverified'); break }
                if ($line -and $line -cnotmatch '^H 100(644|755) ') { throw 'UnsupportedOrHiddenIndexEntry' }
            }
            $headArgs = @('rev-parse','--verify','HEAD^{commit}')
            $targetArgs = @('rev-parse','--verify','--end-of-options',"$target^{commit}")
            $e.HeadCommit = Invoke-ReadOnlyGit $path $headArgs -GitDir $ctx.GitDir
            $head = $e.HeadCommit
            $e.Detached = !(Invoke-ReadOnlyGit $path @('symbolic-ref','-q','HEAD') -AllowNoMatch -GitDir $ctx.GitDir)
            try { $e.TargetCommit = Invoke-ReadOnlyGit $path $targetArgs -GitDir $ctx.GitDir }
            catch { throw 'TargetUnresolved' }
            $sha = $e.TargetCommit
            if ($head -cnotmatch '^[0-9a-f]{40}$' -or $sha -cnotmatch '^[0-9a-f]{40}$') { throw 'UnsupportedObjectId' }
            $e.Rebuild = Get-StewardRebuildReceipt $Entry $sha
            $e.HeadTree = Invoke-ReadOnlyGit $path @('rev-parse',"$head^{tree}") -GitDir $ctx.GitDir
            $e.TargetTree = Invoke-ReadOnlyGit $path @('rev-parse',"$sha^{tree}") -GitDir $ctx.GitDir
            $e.TreeEquivalent = $e.HeadTree -ceq $e.TargetTree
            if (!$e.TreeEquivalent -and (Invoke-ReadOnlyGit $path @('rev-list','--max-count=1',$head,'--not',$sha) -GitDir $ctx.GitDir)) {
                $status = 'PendingDelta'
                $issues.Add('HeadDelta')
            }
            $refs = Get-StewardBranchEvidence $path $ctx $e $issues
            if (@($e.Branches | Where-Object Relation -eq ReviewDelta).Count) {
                $status = 'PendingDelta'
                $issues.Add('ReviewLocalBranches')
            }
            if ($copy) {
                try {
                    $copy = Resolve-StewardPath $copy -Directory
                    $e.Copy = Get-CopyEvidence $path $copy $sha
                } catch { $e.Copy = [ordered]@{Media='Unknown';ContainsCommit=$null;Issue='CopyUnavailable'} }
                if ($e.Copy.Issue -or !$e.Copy.ContainsCommit) { $issues.Add('CopyUnavailable') }
            }
            # This proves object connectivity for the selected commit, not full
            # content integrity, remote history or reproducibility of a build.
            try {
                $check = Invoke-ReadOnlyGit $path @('fsck','--connectivity-only','--no-dangling','--no-reflogs',$sha) -GitDir $ctx.GitDir
                if ($check) { throw 'ConnectivityWarning' }
                $e.HistoryIntegrity = 'LocalConnectivityChecked'
            } catch {
                $e.HistoryIntegrity = 'Unverified'
                $issues.Add('ConnectivityUnverified')
            }
            $files = Get-GitEntries ([IO.Path]::GetDirectoryName($history)) $sha
            $e.LockFiles = @($files.Keys | Where-Object { $_ -match '(?i)(\.lock|[-.]lock\.(json|yaml)|go\.sum|packages\.lock\.json)$' } | Sort-Object)
            $e.MissingRequired = @(
                foreach ($file in $required) {
                    if ($file -isnot [string] -or !$file -or $file -match '(^|[\\/])\.git([\\/]|$)') { throw 'InvalidRequiredFile' }
                    $absolute = Get-LocalPath "$path\$file"
                    if (![IO.File]::Exists($absolute) -or !$files.ContainsKey($file.Replace('\','/'))) { $file }
                }
            )
            if ($e.MissingRequired.Count) { $issues.Add('RequiredFileMissingOrUntracked') }
            $pointers = Invoke-ReadOnlyGit $path @('grep','--no-textconv','-lz','-e','"^version https://git-lfs.github.com/spec/v1$"',$sha,$head,'--') -AllowNoMatch -GitDir $ctx.GitDir
            if ($pointers) {
                $issues.Add('LfsContentUnverified')
                $e.Lfs = @(Get-StewardLfsEvidence $ctx $files $path $pointers)
            }
            if ($Online) { Get-StewardRemoteEvidence $Entry $e $ctx $files $Budget $issues }
            if ($e.SharedHistory) { $issues.Add('SharedHistory') }
            if ($status -ne 'PendingDelta' -and !$issues.Count) {
                if ((Invoke-ReadOnlyGit $path $headArgs -GitDir $ctx.GitDir) -cne $head -or
                    (Invoke-ReadOnlyGit $path $targetArgs -GitDir $ctx.GitDir) -cne $sha -or
                    (Invoke-ReadOnlyGit $path $statusArgs -GitDir $ctx.GitDir) -cne $changes -or
                    (Invoke-ReadOnlyGit $path @('ls-files','-vz','--stage') -GitDir $ctx.GitDir) -cne $index -or
                    (Invoke-ReadOnlyGit $path @('for-each-ref','--count=34','--format=%(objectname)%09%(tree)%09%(refname)','refs/heads','refs/stash') -GitDir $ctx.GitDir) -cne $refs) {
                    throw 'EvidenceChanged'
                }
                if ($completed -and ($target -cmatch '^refs/remotes/' -or $e.Remote -eq 'ArchiveVerified')) { $status = 'Completed' }
                elseif ($e.Remote -eq 'ArchiveVerified') { $status = 'RemoteRecoverable' }
                else { $issues.Add('RemoteNotVerified') }
            }
        }
    } catch { $issues.Add((Get-InspectionIssue $_)) }
    [pscustomobject][ordered]@{
        Path=$path; History=$history; Repository=$repo; TargetVersion=$target; CompletedRequested=$completed
        Status=$status; Issues=$issues.ToArray(); Evidence=[pscustomobject]$e
    }
}

function Get-StewardBatch($Entries, $Budget, [bool]$Network, [bool]$Discover) {
    # Genesis is imported in this local scope only. Its script parameters,
    # strict mode and private helper names must not leak into the dispatcher.
    . (Join-Path $PSScriptRoot 'Source-Preflight.ps1')
    $authorized = @(
        if ($Budget.ContainsKey('Authorized')) { $Budget.Authorized }
        else { foreach ($entry in $Entries) {
            try { Resolve-StewardPath -Path $entry.Path -Directory } catch { continue }
        }
        }
    )
    $gitPath = $null
    if (!$Discover) {
        try {
            $gitPath = Get-StewardGitExecutable (@(Get-StewardProjectRoots $Entries) + @($Budget.Excluded))
        } catch { $gitPath = $null }
    }
    foreach ($entry in $Entries) { Get-StewardTarget $entry $authorized $Budget $Network $Discover }
}

function New-StewardRequestBudget {
    @{Timer=[Diagnostics.Stopwatch]::StartNew();Refs=4;Archives=4;Excluded=@();Reused=0;Verified=[Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)}
}

function Invoke-StewardProjects([hashtable]$Options) {
    $action = $Options['Action']
    if (!$action) { $action = 'inspect' }
    if ($action -notin 'discover','inspect','verify','recovery-plan') { throw 'Expected projects discover, inspect, verify or recovery-plan.' }
    if ([bool]$Options['Root'] -eq [bool]$Options['InputPath']) { throw 'Choose exactly one project root or manifest.' }
    if ($Options['Online'] -and ($action -ne 'verify' -or !$Options['InputPath'])) { throw 'Online verification requires projects verify and an explicit public manifest.' }
    $gaps = [Collections.Generic.List[string]]::new()
    if ($Options['Root']) {
        $rootPath = Resolve-StewardPath $Options['Root'] -Directory
        $entries = @(Find-StewardProject $rootPath $gaps)
        $outside = @($rootPath)
    } else {
        $manifest = Read-StewardJson $Options['InputPath']
        if ($manifest.SchemaVersion -ne 1 -or $manifest.Projects -isnot [array] -or $manifest.Projects.Count -notin (1..1024)) { throw 'Expected schema 1 and 1 to 1024 project targets.' }
        $entries = $manifest.Projects
        foreach ($entry in $entries) { if (!$entry.Path) { throw 'Every project needs a local Path.' } }
        $outside = @(Get-StewardProjectRoots $entries)
    }
    $budget = New-StewardRequestBudget
    $budget.Excluded = $outside
    $budget.Authorized=@(foreach ($entry in $entries) {
        try { Resolve-StewardPath -Path $entry.Path -Directory } catch { continue }
    })
    # A previous report can only change order. Re-evaluate all targets using
    # current roots, public opt-ins, worktree state and a fresh request budget.
    if ($Options['Before']) {
        $prior=Read-StewardJson $Options.Before
        if ($prior.Schema -cne 'cangeq.projects/1' -or $prior.Filter -or $prior.Rows -isnot [array] -or
            $prior.Rows.Count -ne $prior.TotalProjects) { throw 'Supply a complete previous projects report.' }
        $pending=@{}; $aged=@{}
        foreach ($row in $prior.Rows) {
            foreach ($target in $row.Targets) {
                if ($target.Issues -contains 'RequestLimit' -or $target.Issues -contains 'BatchTimeout') { $pending[$target.Path]=1 }
                elseif ($target.Status -eq 'Undetermined' -or !$target.Evidence.AtUtc -or
                    ([datetimeoffset]::UtcNow-[datetimeoffset]$target.Evidence.AtUtc).TotalDays -gt 7) { $aged[$target.Path]=1 }
            }
        }
        $entries=@($entries|Sort-Object {if ($pending[$_.Path]) {0} elseif ($aged[$_.Path]) {1} else {2}})
    }
    $batches=@()
    $targets=@(for ($start=0;$start -lt $entries.Count;$start+=64) {
        $end=[Math]::Min($start+64,$entries.Count)
        $part=@($entries[$start..($end-1)])
        $results=@(Get-StewardBatch $part $budget ([bool]$Options['Online']) ($action -eq 'discover'))
        if ($results.Count -ne $part.Count) { throw 'Incomplete batch. Keep the previous report.' }
        $retry=@($results|Where-Object { $_.Status -eq 'Undetermined' }|ForEach-Object Path)
        $batches+=[pscustomobject]@{ First=$start; Count=$part.Count; Retry=$retry; CheckedUtc=[datetime]::UtcNow.ToString('o') }
        $results
    })
    $identities = @{}
    foreach ($item in $targets) {
        if ($item.History -and $item.Repository) {
            if ($identities.ContainsKey($item.History) -and $identities[$item.History] -ne $item.Repository) { throw 'Conflicting identities for one object database.' }
            $identities[$item.History] = $item.Repository
        }
    }
    $groups = @($targets | Group-Object -Property {
        if ($_.History -and $identities.ContainsKey($_.History)) { $identities[$_.History] }
        elseif ($_.Repository) { $_.Repository }
        elseif ($_.History) { $_.History }
        else { $_.Path }
    })
    $rows = @(
        foreach ($group in $groups) {
            $list = @($group.Group)
            $states = @($list | ForEach-Object Status)
            $status = 'Completed'
            foreach ($state in 'PendingDelta','Undetermined','RemoteRecoverable') {
                if ($state -in $states) { $status = $state; break }
            }
            if ($Options['Filter'] -eq 'Pending' -and $status -ne 'PendingDelta') { continue }
            if ($Options['Filter'] -eq 'Excluded' -and $status -ne 'Completed') { continue }
            $next = switch ($status) {
                PendingDelta { '保留待发源码并核对分支 / Preserve source deltas' }
                Undetermined { '补齐证据和外部输入 / Review missing evidence and inputs' }
                Completed { '默认排除历史任务，另核实副本 / Exclude finished task, verify backups' }
                RemoteRecoverable { '独立重建 / Rebuild independently' }
            }
            [pscustomobject]@{
                Name=$group.Name; Status=$status; Next=$next
                Details=@($list | ForEach-Object { $_.Issues } | Sort-Object -Unique) -join ', '
                Histories=@($list | ForEach-Object History | Where-Object { $_ } | Sort-Object -Unique)
                Targets=$list
            }
        }
    )
    [pscustomobject]@{
        Schema='cangeq.projects/1'; Rows=$rows; TotalProjects=$groups.Count; TotalTargets=$targets.Count
        Network=[ordered]@{Refs=4-$budget.Refs;Archives=4-$budget.Archives;Reused=$budget.Reused}
        Batches=$batches; Requested=$entries.Count; Filter=[string]$Options.Filter
        CoverageGaps=$gaps.ToArray(); OutsideRoots=$outside
        Summary="项目 / Projects $($groups.Count) · 目标 / Targets $($targets.Count) · 范围缺口 / Coverage gaps $($gaps.Count)"
    }
}
