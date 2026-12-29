#requires -Version 5.1
. (Join-Path $PSScriptRoot 'ArchitectureInventory.ps1')
. (Join-Path $PSScriptRoot 'StewardHandoff.ps1')

function Get-CangeqCatalog {
    (Read-StewardJson ([IO.Path]::GetFullPath("$PSScriptRoot\..\config\packages.json"))).Packages
}

function Assert-CangeqRelative([string]$Path) {
    if (!$Path -or $Path.Length -gt 120) { throw 'Use a short relative path.' }
    foreach ($part in $Path.Split('\')) {
        if ($part -notmatch '\A[\p{L}\p{Nd}_-][\p{L}\p{Nd} ._-]*\z' -or $part -match '[ .]$|^(?:con|prn|aux|nul|(?:com|lpt)[0-9¹²³]) *(?:\.|$)' -or
            $part -in 'user','driver','users','windows','windows.old','windowsapps','recovery','boot','efi','program files','programdata','system volume information','appdata','sessions','archived_sessions' -or
            $part -match '\.(?:cmd|bat|exe|msi|vbs|ps1|lnk|js|url|com|dll)$') { throw 'Reserved name, unsafe component or external reference.' }
    }
}

function Get-CangeqTemplates {
    [ordered]@{
        Essential=@('Apps','Data','Cache','Temp','Setup')
        Developer=@('Apps','Apps\runtimes','Apps\tools','Apps\portable','Work','Work\projects','Work\repositories','Work\agents','Work\experiments','Cache','Temp')
        Academic=@('Library','Library\books','Library\papers','Library\datasets')
        Creator=@('Work','Work\media','Library','Library\assets','Cache')
        Custom=@()
    }
}

function New-CangeqProfile($Inventory,[string[]]$Templates=@('Essential','Developer')) {
    Set-StrictMode -Off
    $sets=Get-CangeqTemplates
    $dirs=@(foreach ($name in $Templates) {
        if (!$sets.Contains($name)) { throw 'Unknown layout template.' }
        $sets[$name]
    })
    $keys=@($Inventory.Software | Where-Object Decision -eq Recommend | ForEach-Object Key | Sort-Object -Unique)
    $core='PowerShell7','Notepad3','SevenZip','Git','WindowsTerminal'
    $dev='GitHubCLI','fnm','uv','Go','Rustup','GitLFS','OpenJDK21','MinGW'
    $versionHints=@(foreach ($key in $keys) {
        $item=@($Inventory.Software | Where-Object Key -eq $key)[0]
        if ($item.Version -match '^[0-9][0-9A-Za-z._+-]{0,47}$') { "$key=$($item.Version)" }
    })
    [pscustomobject][ordered]@{
        Format='cangeq.workstation/1'; Created=[datetimeoffset]::UtcNow.ToUnixTimeSeconds()
        Now=@($keys|Where-Object {$_ -in $core}); Development=@($keys|Where-Object {$_ -in $dev})
        Later=@($keys|Where-Object {$_ -notin $core -and $_ -notin $dev})
        Versions=$versionHints; Roots=@('Apps=apps','Data=data','Work=work','Library=library','Temp=temp','Cache=cache','Setup=setup')
        Folders=@($dirs|Sort-Object -Unique); Locations=@()
        Manual=@('Backup','Source','Accounts','Network','Drivers','Licenses','GitIdentity','SSH','Browser','WSL','Projects','Terminal')
    }
}

function Get-CangeqPreferences($Profile) {
    # Pre-Architecture and early Architecture exports have no runtime intent.
    $values=[ordered]@{Configure=$false;StrictLocation=$false;NodeVersion='auto';PnpmVersion='';PythonVersion='3.15'}
    foreach ($key in @($values.Keys)) {
        if ($Profile.PSObject.Properties[$key]) { $values[$key]=$Profile.$key }
    }
    $values
}

function Test-CangeqProfile($Value) {
    $fields='Format','Created','Now','Development','Later','Versions','Roots','Folders','Locations','Manual'
    if ($Value -and $Value.PSObject.Properties['Groups']) {
        $fields+=@('Groups')
        if ($Value.Groups -isnot [array] -or $Value.Groups.Count -gt 3 -or
            @($Value.Groups|Where-Object { $_ -isnot [string] -or $_ -cnotin 'Now','Development','Later' }).Count -or
            @($Value.Groups|Sort-Object -Unique).Count -ne $Value.Groups.Count) { throw 'Invalid active groups.' }
    }
    if ($Value -and $Value.PSObject.Properties['Configure']) {
        $fields+=@('Configure','StrictLocation','NodeVersion','PnpmVersion','PythonVersion')
        if ($Value.Configure -isnot [bool] -or $Value.StrictLocation -isnot [bool] -or
            $Value.NodeVersion -isnot [string] -or $Value.NodeVersion -cnotmatch '\A(auto|[1-9][0-9]{1,2}(\.[0-9]{1,3}\.[0-9]{1,4})?)\z' -or
            $Value.PnpmVersion -isnot [string] -or $Value.PnpmVersion -cnotmatch '\A([1-9][0-9]{0,2}\.[0-9]{1,3}\.[0-9]{1,4})?\z' -or
            $Value.PythonVersion -isnot [string] -or $Value.PythonVersion -cnotmatch '\A3\.[0-9]{1,2}(\.[0-9]{1,4})?\z') { throw 'Check runtime preferences. Use auto or a Node major/exact version, optional exact pnpm and a Python 3 version.' }
    }
    if ($Value -isnot [pscustomobject] -or ($Value.PSObject.Properties.Name -join ',') -cne ($fields -join ',') -or
        $Value.Format -isnot [string] -or $Value.Format -cne 'cangeq.workstation/1' -or
        ($Value.Created -isnot [long] -and $Value.Created -isnot [int]) -or $Value.Created -le 0 -or $Value.Created -gt [datetimeoffset]::UtcNow.ToUnixTimeSeconds()+300) { throw 'Unsupported profile structure or timestamp.' }
    $catalog=@(Get-CangeqCatalog)
    $packages=@{};$roots=@{};$destinations=@{}
    foreach ($name in $fields[2..10]) {
        $values=$Value.$name
        if ($values -isnot [array] -or $values.Count -gt 128) { throw "Invalid list or too many $name entries." }
        $seen=@{}
        foreach ($v in $values) {
            if ($v -isnot [string] -or !$v -or $v.Length -gt 150 -or $seen.ContainsKey($v)) { throw "Invalid or duplicate $name entry." }
            $seen[$v]=$true
            $parts=$v.Split('=')
            $id=$parts[0]
            switch ($name) {
                {$_ -in 'Now','Development','Later'} {
                    if ($v -cnotin $catalog.Key -or $packages.ContainsKey($v)) { throw 'Unknown or duplicate package.' }
                    $packages[$v]=$true
                }
                {$_ -in 'Roots','Versions','Locations'} {
                    if ($parts.Count -ne 2 -or $seen.ContainsKey("id=$id")) { throw "Duplicate or invalid $name key." }
                    $seen["id=$id"]=$true
                    if ($name -eq 'Roots') {
                        if ($id -cnotin 'Apps','Work','Data','Temp','Cache','Setup','Library' -or $parts[1].Contains('\') -or $destinations.ContainsKey($parts[1])) { throw 'Overlapping or unknown roots.' }
                        Assert-CangeqRelative $parts[1]
                        $roots[$id]=$parts[1]; $destinations[$parts[1]]=$true
                    } elseif ($name -eq 'Versions') {
                        if ($id -cnotin $catalog.Key -or $parts[1] -cnotmatch '\A[0-9][0-9A-Za-z._+-]{0,47}\z') { throw 'Unsupported version hint.' }
                    } else {
                        if ($id -cnotin $catalog.Key -or $id -notin $packages.Keys -or ($catalog|Where-Object Key -eq $id).Deployment.LocationRole -ne 'Apps') { throw 'Package location cannot be requested.' }
                        Assert-CangeqRelative $parts[1]
                    }
                }
                'Folders' {
                    Assert-CangeqRelative $v
                    if ($v.Split('\')[0] -cnotin $roots.Keys) { throw 'Unknown parent role.' }
                }
                'Manual' {
                    if ($v -cnotin 'Backup','Source','Accounts','Network','Drivers','Licenses','GitIdentity','SSH','Browser','WSL','Projects','Terminal','VPN','Julia','TeX','Rust','Node','Python','Codex','Qoder','Go','Java','Containers') { throw 'Unknown manual step.' }
                }
            }
        }
    }
    $occupied=@('runtimes','tools','whinset')
    foreach ($pkg in $catalog) {
        if ($pkg.Deployment.LocationRole -ne 'Apps') { continue }
        $path=$pkg.Deployment.Subdirectory
        foreach ($entry in $Value.Locations) { if ($entry.Split('=')[0] -eq $pkg.Key) { $path=$entry.Split('=')[1] } }
        foreach ($other in $occupied) {
            if (($path+'\').StartsWith(($other+'\'),[StringComparison]::OrdinalIgnoreCase) -or ($other+'\').StartsWith(($path+'\'),[StringComparison]::OrdinalIgnoreCase)) { throw 'Overlapping software destinations.' }
        }
        $occupied+=$path
    }
    if ($roots.Count -ne 7) { throw 'Missing root roles.' }
}

function New-CangeqEnvelope($Profile) {
    Test-CangeqProfile $Profile
    $payload=ConvertTo-Json -InputObject $Profile -Depth 6 -Compress
    [pscustomobject][ordered]@{Schema='cangeq.portable/1';Sha256=Get-StewardPayloadDigest $payload;Payload=$payload}
}

function Read-CangeqProfile([string]$Path,[string]$ExpectedDigest='') {
    $file=Resolve-StewardPath $Path
    if ($file -notmatch '\.json\z') { throw 'Select a portable JSON document.' }
    $stream=[IO.File]::Open($file,'Open','Read','Read')
    try {
        if ($stream.Length -gt 128KB) { throw 'Profile exceeds 128 KiB.' }
        $reader=[IO.StreamReader]::new($stream,[Text.UTF8Encoding]::new($false,$true),$false)
        try { $raw=$reader.ReadToEnd() } finally { $reader.Dispose() }
    } finally { $stream.Dispose() }
    # Restrict the outer frame before parsing, including duplicate keys and nesting.
    if ($raw -cnotmatch '\A\{"Schema":"cangeq.portable/1","Sha256":"[a-f0-9]{64}","Payload":"(?:[^"\\]|\\.)*"\}\z') { throw 'Invalid portable envelope.' }
    $doc=ConvertFrom-StewardJson $raw
    if ($doc.Sha256 -cne (Get-StewardPayloadDigest $doc.Payload) -or
        ($ExpectedDigest -and $ExpectedDigest -cne $doc.Sha256) -or $doc.Payload.Length -gt 65536 -or
        $doc.Payload -match '[{}].*[{}].*[{}]|\[[^\]]*\[') { throw 'Integrity or depth check failed.' }
    $profile=ConvertFrom-StewardJson $doc.Payload
    Test-CangeqProfile $profile
    if ((ConvertTo-Json -InputObject $profile -Compress -Depth 6) -cne $doc.Payload) { throw 'Noncanonical or ambiguous profile.' }
    $profile
}

function Update-CangeqProfile($Previous,$Inventory) {
    $next=New-CangeqProfile $Inventory
    $changes=@(foreach ($line in $next.Versions) {
        $key=$line.Split('=')[0]
        $old=@($Previous.Versions|Where-Object {$_.Split('=')[0] -eq $key})
        if (!$old.Count) { "Added $line" }
        elseif ($old[0] -cne $line) { "Version $($old[0]) -> $line" }
    })
    foreach ($line in $Previous.Versions) {
        if ($line.Split('=')[0] -notin @($next.Versions|ForEach-Object {$_.Split('=')[0]})) { $changes+="No longer observed $line" }
    }
    foreach ($name in 'Now','Development','Later','Roots','Folders','Locations','Manual') { $next.$name=@($Previous.$name) }
    if ($Previous.PSObject.Properties['Groups']) { $next|Add-Member NoteProperty Groups @($Previous.Groups) }
    if ($Previous.PSObject.Properties['Configure']) {
        foreach ($p in (Get-CangeqPreferences $Previous).GetEnumerator()) { $next|Add-Member NoteProperty $p.Key $p.Value }
    }
    $next.Later+=@($next.Versions|ForEach-Object {$_.Split('=')[0]}|Where-Object {$_ -notin @($Previous.Versions|ForEach-Object {$_.Split('=')[0]}) -and $_ -notin ($next.Now+$next.Development+$next.Later)})
    [pscustomobject]@{ Profile=$next; Changes=$changes }
}

function Invoke-CangeqWorkstation($Options) {
    $changes=@()
    $action=$Options.Action
    if ($action -in 'preview','refresh') {
        $profile=Read-CangeqProfile $Options.InputPath $Options.ExpectedReviewHash
    }
    if ($action -in 'capture','refresh') {
        $inv=Get-CangeqInventory
        if ($action -eq 'capture') { $profile=New-CangeqProfile $inv }
        else { $update=Update-CangeqProfile $profile $inv; $profile=$update.Profile; $changes=$update.Changes }
    } elseif ($action -ne 'preview') { throw 'Choose capture, refresh or preview.' }
    $envelope=New-CangeqEnvelope $profile
    $preferences=Get-CangeqPreferences $profile
    $total=$profile.Now.Count+$profile.Development.Count+$profile.Later.Count
    [pscustomobject]@{
        Schema='cangeq.preview/1'; Profile=$profile; Changes=$changes; Sha256=$envelope.Sha256; EraseAuthorized=$false
        Preferences=$preferences
        Summary="离线审阅 / Offline review · $total packages · $($profile.Folders.Count) folders · Configure=$($preferences.Configure) · Node=$($preferences.NodeVersion) · pnpm=$($preferences.PnpmVersion) · Python=$($preferences.PythonVersion) · SHA-256 $($envelope.Sha256)"
        Rows=@(foreach ($tier in 'Now','Development','Later','Folders','Manual') { foreach ($v in $profile.$tier) { [pscustomobject]@{Group=$tier;Item=$v} } })
        OutputEnvelope=$envelope
    }
}
