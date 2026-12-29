# Convert reviewed preferences to the existing local settings and workspace contracts.
# Output is rebuilt from the signed-off package keys, never from old observations.
function New-CangeqLayout {
    param($Profile,$Volume,[hashtable]$Pinned=@{},[string[]]$Selected=@(),[switch]$Configure)
    $root=@{}; $mounts=@{}
    foreach ($line in $Profile.Roots) {
        $key,$name=$line.Split('=')
        $disk=if ($Pinned.ContainsKey($key)) { $Pinned[$key] } else { $Volume }
        if (!$disk -or $disk.Removable -or $disk.FileSystem -ne 'NTFS' -or $disk.Drive -notmatch '^[A-Z]:\\$') { throw 'Select an identified fixed NTFS work volume.' }
        $mounts[$key]=$disk
        $root[$key]=$disk.Drive+$name
    }
    $roots=[pscustomobject][ordered]@{
        Apps=$root.Apps;Runtime=$root.Apps+'\runtimes';Tools=$root.Apps+'\tools';Data=$root.Data
        Cache=$root.Cache;Temp=$root.Temp+'\whinset';Projects=$root.Work;State=$root.Data+'\whinset'
        Artifacts=$root.Cache+'\whinset\artifacts';Cli=$root.Apps+'\whinset'
    }
    $protected=@(foreach ($drive in @($mounts.Values.Drive | Sort-Object -Unique)) { $drive+'user'; $drive+'driver' })
    $policy=[pscustomobject][ordered]@{ProtectedPaths=$protected;SystemInstallExceptions=@();UvLinkMode='auto'}
    if ($Profile.Locations.Count) { $policy | Add-Member NoteProperty PackageDirectories @($Profile.Locations) }
    $request=[pscustomobject][ordered]@{SchemaVersion=1; Layout='SplitRoots';Roots=$roots;Policy=$policy;Bindings=@()}
    $storage=Get-WhinsetStorageLayout -Storage $request
    $directories=@(foreach ($folder in $Profile.Folders) {
        $parent=$folder.Split('\')[0]
        $role=switch ($parent) { Library {'Library'} Cache {'Scratch'} Temp {'Scratch'} Setup {'Archive'} default {'Workspace'} }
        [pscustomobject][ordered]@{Role=$role;Path=$root[$parent]+$folder.Substring($parent.Length);VolumeId=$mounts[$parent].VolumeId;Optional=$false;Enabled=$true}
    })
    $blueprint=[pscustomobject][ordered]@{SchemaVersion=1;Directories=$directories}
    if ($directories.Count) { Test-WhinsetBlueprint $blueprint }
    $baseline=Read-WhinsetGenesisSettings -Path (Join-Path (Get-WhinsetRepositoryRoot) 'config/genesis.json')
    $settings=$null
    $runtime=@{}
    if ($Configure -and 'fnm' -in $Selected) {
        $runtime.NodeVersion=Get-WhinsetStorageValue $Profile NodeVersion 'auto'
        $runtime.PnpmVersion=Get-WhinsetStorageValue $Profile PnpmVersion ''
    }
    if ($Selected.Count) {
        $baseline.Storage=$request
        $baseline.Selection.Packages=@($Selected)
        $baseline.Selection.ConfigureEnvironment=$Configure.IsPresent
        if ($Configure -and 'uv' -in $Selected) { $baseline.Selection.PythonVersion=Get-WhinsetStorageValue $Profile PythonVersion '3.15' }
        $settings=ConvertTo-WhinsetGenesisSettings $baseline
    }
    $catalog=Read-WhinsetCatalog -Path (Join-Path (Get-WhinsetRepositoryRoot) 'config/packages.json')
    $items=@(foreach ($key in $Selected) {
        $package=@($catalog.Packages|Where-Object Key -ceq $key)
        if ($package.Count -ne 1) { throw 'Unknown package key.' }
        $target=Get-WhinsetPackageLocation $key $storage
        $mode=if ($key -eq 'Rustup') { 'ToolManaged' } elseif ($target) { 'Request' } else { 'Vendor' }
        if ($target -and $directories.Count -and $directories.Path -contains $target) { throw "Directory overlaps installation target for $key." }
        [pscustomobject]@{Key=$key;Desired=$target;Mode=$mode;Source=$package[0].Source;Id=$package[0].Id;Privilege=$package[0].Privilege}
    })
    $variables=Get-WhinsetStorageEnvironment ([pscustomobject]@{Request=[pscustomobject]@{Storage=$request;Packages=$Selected}})
    $diff=@(foreach ($n in $variables.Keys) {
        $current=[Environment]::GetEnvironmentVariable($n,'User')
        [pscustomobject]@{Key=$n;Status=$(if($current -eq $variables[$n]){'Same'}elseif($current){'Change'}else{'New'});Desired=$variables[$n];PreviousHash=Get-WhinsetHashText (Get-WhinsetCanonicalJson @($n,$current))}
    })
    $pathSteps=@()
    if ('uv' -in $Selected) {
        $pathSteps+="prepend $($roots.Tools)\uv-launcher"
        if ($Configure) { $pathSteps+="prepend $($roots.Tools)\python-bin, append $($roots.Tools)\uv-bin" }
    }
    if ($runtime.Count) {
        $pathSteps+="prepend $($roots.Runtime)\Node (resolved version only)"
        if ($runtime.PnpmVersion) { $pathSteps+="prepend $($roots.Tools)\pnpm\$($runtime.PnpmVersion)" }
    }
    if ($pathSteps.Count) {
        $prior=@(foreach ($scope in 'Machine','User') { Get-WhinsetRawEnvironmentEntry -Scope $scope -Name Path })
        $diff+=[pscustomobject]@{Key='User PATH';Status='Review';Desired=$pathSteps -join ' / ';PreviousHash=Get-WhinsetHashText (Get-WhinsetCanonicalJson $prior)}
    }
    [pscustomobject]@{Runtime=$runtime;Settings=$settings;Blueprint=$blueprint;Protected=$protected;Apps=$items;Roots=$roots;Environment=$diff;Mounts=$mounts}
}

function Get-CangeqDirectoryReview {
    param($Layout,[string]$ExpectedHash='')
    $plan=Get-WhinsetWorkspacePlan $Layout.Blueprint $Layout.Protected
    $capacity=@(foreach ($disk in @($Layout.Mounts.Values|Sort-Object Drive -Unique)) {
        $live=Get-WhinsetWorkspaceVolume $disk.Drive[0]
        if ($live.VolumeId -cne $disk.VolumeId -or $live.FreeGB -le 0) { throw 'Volume changed or insufficient space. Review the layout again.' }
        [pscustomobject]@{Drive=$live.Drive;VolumeId=$live.VolumeId;FreeGB=$live.FreeGB;Download=$null;Unpack=$null;Install=$null;Cache=$null;Peak=$null}
    })
    $identity=[ordered]@{Workspace=$plan.ReviewHash;Volumes=$capacity;Settings=$Layout.Settings;Environment=$Layout.Environment;Runtime=$Layout.Runtime}
    $digest=Get-WhinsetHashText (Get-WhinsetCanonicalJson $identity)
    if ($ExpectedHash) {
        if ($env:CANGEQ_ACCESS_BINDINGS) { throw 'Inspection session only.' }
        if ($plan.Blocked -or $digest -cne $ExpectedHash) { throw 'Layout, free space or identity changed. Preview again.' }
        Invoke-WhinsetDirectoryPlan $Layout.Blueprint $plan $Layout.Protected
        $plan.Blocked=@($plan.Items|Where-Object Blocked).Count -gt 0
    }
    [pscustomobject]@{Hash=$digest;Blocked=$plan.Blocked;Items=$plan.Items;Capacity=$capacity;Apps=$Layout.Apps}
}

function Get-CangeqMachineConflicts($Layout,[string]$MachinePath) {
    $commands=@()
    if ($Layout.Runtime.Count) {
        $commands+=@('node','npm')
        if ($Layout.Runtime.PnpmVersion) { $commands+='pnpm' }
    }
    if ($Layout.Settings.Selection.ConfigureEnvironment -and 'uv' -in $Layout.Settings.Selection.Packages) { $commands+='python' }
    if (!$commands.Count) { return }
    foreach ($folder in $MachinePath.Split(';')) {
        $dir=$folder.Trim().Trim('"').TrimEnd('\')
        if (!$dir -or !(Test-WhinsetDiscoveryPath $dir)) { continue }
        foreach ($name in $commands) {
            foreach ($ext in 'exe','cmd','bat','ps1') {
                $path="$dir\$name.$ext"
                if ([IO.File]::Exists($path)) {
                    "系统 PATH 优先 / Machine PATH takes precedence: $path. 关闭初始化或先处理冲突 / Disable setup or resolve the conflict first."
                    break
                }
            }
        }
    }
}

function Get-CangeqLocationPause($Mode,$Operation,[bool]$Strict) {
    if (!$Strict -or $Operation.Action -ne 'install' -or ($Mode -eq 'ManagedCopy' -and $Operation.InstallLocation)) { return '' }
    switch ($Mode) {
        Vendor {'厂商控制位置 / Vendor controls the destination'}
        ToolManaged {'工具管理位置 / Manager controls the destination'}
        default {'安装器可能忽略位置 / Installer may ignore the request'}
    }
}

function Get-CangeqInstallationReview {
    param($Layout,[switch]$StrictLocation)
    if ($env:CANGEQ_ACCESS_BINDINGS) { throw 'Inspection session only.' }
    if (!$Layout.Settings) { throw 'No software selected.' }
    $storage=Get-WhinsetStorageLayout -Storage $Layout.Settings.Storage
    $storage.Bindings=@(Get-WhinsetStorageBindings $storage)
    $Layout.Settings.Storage=ConvertTo-WhinsetStorageRequest $storage
    $selection=$Layout.Settings.Selection
    $argsPlan=@{Profile='Custom';Storage=$Layout.Settings.Storage;Package=$selection.Packages;ConfigureEnvironment=$selection.ConfigureEnvironment;SkipCondaInit=$selection.SkipCondaInit;PythonVersion=$selection.PythonVersion}
    foreach ($pair in $Layout.Runtime.GetEnumerator()) { $argsPlan[$pair.Key]=$pair.Value }
    $plan=New-WhinsetPlan -CatalogPath (Join-Path (Get-WhinsetRepositoryRoot) 'config/packages.json') @argsPlan
    $rows=@(foreach ($op in $plan.Operations) {
        if ($op.Kind -eq 'package') {
            $mode=if ($op.Action -eq 'none') {'Reuse'} elseif ($op.Action -in 'fail-review','fail-conflict') {'Conflict'} elseif ($op.PackageKey -in 'OpenJDK21','SysinternalsSuite') {'ManagedCopy'} elseif ($op.PackageKey -eq 'Rustup') {'ToolManaged'} elseif (!$op.InstallLocation) {'Vendor'} else {'Request'}
            $actual=Get-WhinsetStorageValue $op.Observation 'Path' ''
            $origin=Get-WhinsetStorageValue $op.Observation 'Origin' 'Unknown'
            $pause=Get-CangeqLocationPause $mode $op $StrictLocation.IsPresent
            [pscustomobject]@{Key=$op.PackageKey;Action=$op.Action;Mode=$mode;Privilege=$op.Privilege;Desired=$op.InstallLocation;Observed=$actual;Evidence=$origin;Paused=[bool]$pause;PauseReason=$pause}
        }
    })
    $conflicts=@(Get-CangeqMachineConflicts $Layout ([Environment]::GetEnvironmentVariable('Path','Machine')))
    [pscustomobject]@{Hash=Get-WhinsetReviewHash $plan;Args=$argsPlan;Items=$rows;Blockers=@($plan.Blockers)+$conflicts;Warnings=@($plan.Warnings);Steps=@($plan.Operations|Select-Object Id,Action,Privilege,Description)}
}
