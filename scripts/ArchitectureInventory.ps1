# Local metadata only. No WinGet invocation, profile loading or installer discovery.
. (Join-Path $PSScriptRoot 'Steward.Common.ps1')
. (Join-Path $PSScriptRoot 'StewardInspect.ps1')

function Get-CangeqSafeLabel([string]$Value) {
    if ($Value.Length -gt 150 -or $Value -match '[@\\/:=]|(?i)password|token|secret|[\x00-\x1f\u202a-\u202e]') { return '(redacted)' }
    $Value
}

function Get-CangeqInventory([string]$ProcessPath=$env:Path,[int]$Seconds=75) {
    Set-StrictMode -Off
    $time=[Diagnostics.Stopwatch]::StartNew()
    $issues=[Collections.Generic.List[string]]::new()
    $seen=@{}
    $catalog=(Read-StewardJson ([IO.Path]::GetFullPath("$PSScriptRoot\..\config\packages.json"))).Packages
    function Add-CangeqObservation($Name,$Version,$Architecture,$Scope,$Source,$Id,$Location,$Publisher,$KeyHint) {
        if (!$Name) { return }
        $name=Get-CangeqSafeLabel $Name
        $version=Get-CangeqSafeLabel $Version
        $id=Get-CangeqSafeLabel $Id
        $publisher=Get-CangeqSafeLabel $Publisher
        $identity="$scope|$name|$version|$architecture|$publisher"
        if ($seen.ContainsKey($identity)) {
            $previous=$seen[$identity]
            $previous.Sources=@($previous.Sources+$Source|Sort-Object -Unique)
            if ($previous.RegisteredId -ne $Id -or ($location -and $location -ne $previous.Location)) {
                $previous.Decision='Confirm';$previous.Reason='Conflicting evidence';$previous.Key=''
            }
            return
        }
        $locationState='Unknown'
        if ($location) {
            $locationState=Get-StewardPathState $Location
            if ($locationState -notin 'Observed','Missing') { $location='' }
        }
        $key='';$matchType='Unmapped';$decision='Unknown'
        if ($id -match '^[a-z0-9][a-z0-9._+-]+$') {
            $match=@($catalog|Where-Object { $_.Id -eq $id -and $_.Source -eq 'winget' })
            if ($match.Count -eq 1) { $key=$match[0].Key;$matchType='Exact registered WinGet ID' }
        }
        if (!$key -and $KeyHint) { $key=$KeyHint; $matchType='Verified product metadata' }
        if ($key -and $locationState -in 'Unknown','Observed' -and $version -and $version -ne '(redacted)') {
            $decision='Recommend'
        } elseif ($source -eq 'Appx' -and $Name -match '^(?:Microsoft\.(?:Windows\.|NET\.|UI\.|VCLibs|WindowsAppRuntime|Win32WebView|Services\.Store|DirectX|LanguageExperiencePack|HEIF|VP9|AV1)|Windows\.|[0-9a-f-]{36}$)|(?:\.resources$)') {
            $decision='Exclude';$matchType='OS component or framework, recheck with Windows Update'
        } elseif ($name -match '(?i)redistributable|runtime [\d.]|targeting pack|apphost pack|update for|language pack|driver|驱动|组件|补丁|hotfix') {
            $decision='Exclude';$matchType='Dependency, update or driver, verify separately'
        } elseif ($name -match 'office|adobe|vpn|network|license|weixin|微信|腾讯|codex|qoder|docker|linux|ubuntu|visual studio|wsl|edge|browser') {
            $decision='Manual';$matchType='Account, vendor, licensed or data-dependent component'
        } elseif ($key -or $id -or $publisher -or $source -eq 'Appx') { $decision='Confirm' }
        if ($key -and $decision -ne 'Recommend') { $matchType='Incomplete registration or unresolved location' }
        $seen[$identity]=[pscustomobject][ordered]@{
            Name=$Name; Version=$Version; Architecture=$Architecture; Scope=$Scope; Sources=@($Source)
            Publisher=$publisher; Location=$Location; LocationState=$locationState; RegisteredId=$id
            Key=$key; Decision=$decision; Reason=$matchType
        }
    }
    foreach ($hive in 'LocalMachine','CurrentUser') {
        foreach ($view in 'Registry64','Registry32') {
            $source="$hive/$view"
            try {
                $base=[Microsoft.Win32.RegistryKey]::OpenBaseKey($hive,$view)
                $root=$base.OpenSubKey('SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall')
                if (!$root) { $issues.Add("$source absent");continue }
                $i=0
                foreach ($sub in $root.GetSubKeyNames()) {
                    if (++$i -gt 4096 -or $time.Elapsed.TotalSeconds -gt $Seconds) { $issues.Add("$source truncated"); break }
                    try {
                        $key=$root.OpenSubKey($sub)
                        if (!$key) { $issues.Add("$source entry unavailable");continue }
                        $n=$key.GetValue('DisplayName','',1)
                        if (!$n) { continue }
                        $id=$key.GetValue('WinGetPackageIdentifier','',1)
                        $p=$key.GetValue('Publisher','',1)
                        $loc=$key.GetValue('InstallLocation','',1)
                        $v=$key.GetValue('DisplayVersion','',1)
                        if (!$loc -and ($n -in 'GitHub CLI','Google Chrome' -or $n -match '^7-Zip [0-9.]+ \(x64(?: edition)?\)$')) {
                            $icon=[string]$key.GetValue('DisplayIcon','',1)
                            if ($icon -match '^"?([a-z]:\\[^"]+\\[^"\\]+\.exe)"?(?:,\d+)?$' -and (Get-StewardPathState $Matches[1] -File) -eq 'Observed') {
                                $loc=[IO.Path]::GetDirectoryName($Matches[1])
                                if ($n -eq 'Google Chrome' -and $loc.EndsWith('\Application')) { $loc=[IO.Path]::GetDirectoryName($loc) }
                            }
                        }
                        $hint=''
                        # Only exact known product + publisher pairs with file evidence qualify.
                        foreach ($rule in @(
                            @('^Git(?: version [0-9.]+(?:\.windows\.\d+)?)?$','^The Git Development Community$','Git','cmd\git.exe'),
                            @('^GitHub CLI$','^GitHub,? Inc\.?$','GitHubCLI','gh.exe'),
                            @('^7-Zip [0-9.]+ \(x64(?: edition)?\)$','^Igor Pavlov$','SevenZip','7z.exe'),
                            @('^Notepad3(?: \(x64\))?(?: [0-9.]+)?$','^(Rizonesoft(?:\.com)?|Rizone Technologies)$','Notepad3','Notepad3.exe'),
                            @('^PowerShell 7(?:-x64| \(.+\))?$','^Microsoft Corporation$','PowerShell7','pwsh.exe'),
                            @('^Microsoft Build of OpenJDK +21\.[0-9.+]+ \(x64\)$','^Microsoft$','OpenJDK21','bin\java.exe'),
                            @('^Google Chrome$','^Google LLC$','Chrome','Application\chrome.exe'),
                            @('^Go Programming Language amd64 go[0-9.]+$','^https?://go\.dev/?$','Go','bin\go.exe')
                        )) {
                            if (!$id -and $loc -and $n -match $rule[0] -and $p -match $rule[1] -and
                                (Get-StewardPathState ($loc.TrimEnd('\')+'\'+$rule[3]) -File) -eq 'Observed') { $hint=$rule[2] }
                        }
                        Add-CangeqObservation $n $v 'Unverified' $hive $source $id $loc $p $hint
                    } catch { $issues.Add("$source partial") } finally { if ($key) { $key.Dispose() } }
                }
            } catch { $issues.Add("$source denied or unavailable") } finally { if ($root) {$root.Dispose()}; if ($base) {$base.Dispose()} }
        }
    }
    try {
        $apps=[Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\Repository\Packages')
        if (!$apps) { throw 'No Appx registration view.' }
        $i=0
        foreach ($family in $apps.GetSubKeyNames()) {
            if (++$i -gt 4096 -or $time.Elapsed.TotalSeconds -gt $Seconds) { $issues.Add('Appx truncated');break }
            if ($family -match '^([\w.-]+)_(\d+\.\d+\.\d+\.\d+)_([a-z0-9]+)_([^_]*)_([a-z0-9]+)$') {
                $n=$Matches[1];$v=$Matches[2];$arch=$Matches[3];$resource=$Matches[4];$pub=$Matches[5]
                $hint=''
                if (!$resource -and $n -ceq 'Microsoft.WindowsTerminal' -and $pub -ceq '8wekyb3d8bbwe') { $hint='WindowsTerminal' }
                if (!$resource -and $n -ceq 'Microsoft.PowerShell' -and $pub -ceq '8wekyb3d8bbwe' -and $v.StartsWith('7.')) { $hint='PowerShell7' }
                if ($resource) { $n+='.resources' }
                Add-CangeqObservation $n $v $arch CurrentUser Appx '' '' $pub $hint
            } else { $issues.Add('Unrecognized Appx entry') }
        }
    } catch { $issues.Add('Appx partial or unavailable') } finally { if ($apps) { $apps.Dispose() } }

    $paths=[ordered]@{Machine=[Environment]::GetEnvironmentVariable('Path','Machine');User=[Environment]::GetEnvironmentVariable('Path','User');Process=$ProcessPath}
    $resolutions=@{}
    $pathEvidence=@(foreach ($scope in $paths.Keys) {
        $index=0
        foreach ($item in $paths[$scope].Split(';')) {
            $dir=$item.Trim().Trim('"').TrimEnd('\')
            if (!$dir) { continue }
            if (++$index -gt 256 -or $time.Elapsed.TotalSeconds -gt $Seconds) { $issues.Add("$scope PATH truncated");break }
            if (!$resolutions.ContainsKey($dir)) {
                $state=Get-StewardPathState $dir
                $commands=@(if ($state -eq 'Observed') {
                    foreach ($tool in 'powershell','pwsh','wt','notepad3','git','git-lfs','gh','python','python3','py','uv','pipx','conda','node','fnm','npm','pnpm','corepack','cargo','rustc','rustup','go','java','javac','dotnet','cmake','clang','cl','gcc','g++','docker','podman','wsl','winget','scoop','choco','julia','latex','codex','qoder') {
                        foreach ($ext in 'exe','cmd','bat','ps1') {
                            $candidate="$dir\$tool.$ext"
                            try {
                                $attrs=[IO.File]::GetAttributes($candidate)
                                if ($attrs -band 0x541400) { continue }
                            } catch {
                                if ($_.Exception.GetBaseException() -isnot [IO.FileNotFoundException]) { $issues.Add("$scope PATH tool unavailable") }
                                continue
                            }
                            $status=Get-StewardPathState $candidate -File
                            $version=''
                            if ($status -eq 'Observed' -and $ext -eq 'exe') {
                                try { $version=Get-CangeqSafeLabel ([Diagnostics.FileVersionInfo]::GetVersionInfo($candidate).ProductVersion) } catch { $status='VersionUnknown' }
                            }
                            [pscustomobject]@{Name=$tool;Extension=$ext;Status=$status;Version=$version}
                        }
                    }
                })
                $resolutions[$dir]=@{State=$state;Commands=$commands}
            }
            $r=$resolutions[$dir]
            $label=if ($r.State -in 'Observed','Missing' -and $dir -notmatch '[@=]|token|secret|password|sessions') {$dir.Replace($env:USERPROFILE,'%USERPROFILE%')} else {'(excluded)'}
            [pscustomobject]@{Scope=$scope;Rank=$index;Directory=$label;State=$r.State;Commands=$r.Commands}
        }
    })
    $known=@(Get-StewardFolderRows | Select-Object Key,Status,@{n='Location';e={if($_.Status -eq 'Observed'){$_.Value.Replace($env:USERPROFILE,'%USERPROFILE%')}}})
    $wsl=@(Get-StewardRegistryRows ([Microsoft.Win32.Registry]::CurrentUser) 'SOFTWARE\Microsoft\Windows\CurrentVersion\Lxss' WSL User | Select-Object Kind,Status,@{n='Name';e={Get-CangeqSafeLabel $_.Key}})
    [pscustomobject][ordered]@{
        Schema='cangeq.inventory/1'; ObservedUtc=[DateTime]::UtcNow.ToString('o'); Seconds=$time.Elapsed.TotalSeconds
        OS=[Environment]::OSVersion.VersionString; Architecture=$env:PROCESSOR_ARCHITECTURE; Locale=[Globalization.CultureInfo]::CurrentCulture.Name
        Software=@($seen.Values|Sort-Object Name,Version,Scope); Paths=$pathEvidence; Folders=$known; WSL=$wsl
        Gaps=@($issues|Group-Object|Select-Object Name,Count); Terminal='MetadataOnly'; EraseAuthorized=$false
    }
}
