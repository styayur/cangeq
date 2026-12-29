# Inspection deliberately has no dependency on setup, WinGet, profiles or the session logger.
# Rows describe observations. Different sources and conflicting versions remain separate.
function Get-StewardObservationFailure($ErrorRecord) {
    $ex = $ErrorRecord.Exception.GetBaseException()
    if ($ex -is [UnauthorizedAccessException] -or $ex -is [Security.SecurityException] -or
        $ex.HResult -eq -2147024891 -or $ex.Message -match 'AccessDenied|Access is denied') { return 'Denied' }
    if ($ex -is [IO.FileNotFoundException] -or $ex -is [IO.DirectoryNotFoundException] -or
        $ex.Message -match '^(Missing|NotFound)') { return 'Missing' }
    if ($ex -is [IO.DriveNotFoundException] -or $ex.Message -eq 'Offline') { return 'Offline' }
    return 'Error'
}

function New-StewardObservation($Kind,$Key,$Value,$Source,$Scope,$Status='Observed',$Reason='') {
    [pscustomobject][ordered]@{
        Kind=$Kind; Key=$Key; Value=$Value; Source=$Source; Scope=$Scope; Status=$Status; Reason=$Reason
    }
}

function Get-StewardPathState([string]$Path,[switch]$File) {
    # Query attributes one component at a time. Never use Test-Path on an unresolved final path.
    if ($Path -notmatch '^[A-Z]:[\\/]' -or $Path -match '[\x00-\x1f*?"<>|%]' -or
        $Path -match '[\\/](?:sessions|archived_sessions)(?:[\\/]|$)' -or
        $Path.Substring(3) -match ':|(^|[\\/])(\.\.?|CON|NUL|AUX|PRN|COM[0-9¹²³]|LPT[0-9¹²³])(\.|[\\/]|$)|[. ]([\\/]|$)') {
        return 'NotRun'
    }
    try {
        try { Assert-CangeqAccess $Path } catch { return 'NotRun' }
        $drive=[IO.DriveInfo]::new($Path.Substring(0,3))
        if ($drive.DriveType -eq 'NoRootDirectory') {return 'Offline'}
        if ($drive.DriveType -notin 'Fixed','Removable','Ram') {return 'NotRun'}
        if (!$drive.IsReady) {return 'Offline'}
        $cursor=$drive.Name
        $attributes=[IO.FileAttributes]::Directory
        foreach ($part in $Path.Substring(3) -split '[\\/]') {
            if (!$part) {continue}
            $cursor=[IO.Path]::Combine($cursor,$part)
            $attributes=[IO.File]::GetAttributes($cursor)
            if ($attributes -band 0x541400) {return 'Partial'} # reparse, offline or recall
        }
        if ([bool]($attributes -band [IO.FileAttributes]::Directory) -eq [bool]$File) {return 'Missing'}
        'Observed'
    } catch { Get-StewardObservationFailure $_ }
}

function Get-StewardLocationRow($Kind,$Key,$Path,$Source,$Scope,[switch]$File) {
    $status=Get-StewardPathState $Path -File:$File
    $reason=switch ($status) {
        Partial {'Link or cloud placeholder. Target not followed.'}
        NotRun {'Unresolved, excluded or non-local path.'}
        Observed {''}
        default {"Location check: $status"}
    }
    New-StewardObservation $Kind $Key $Path $Source $Scope $status $reason
}

function Get-StewardPrivateId([string]$Id) {
    if ([string]::IsNullOrWhiteSpace($Id)) {return $null}
    $sha=[Security.Cryptography.SHA256]::Create()
    try { [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Id.Trim().ToUpperInvariant()))).Replace('-','') }
    finally { $sha.Dispose() }
}

function Get-StewardTopology($Volumes,$Partitions,$Disks) {
    # Join by the current partition mapping only. Disk number is never an identity.
    foreach ($v in $Volumes) {
        $letter=[string]$v.DriveLetter
        if ($letter -notmatch '^[A-Z]$') {continue}
        $p=@($Partitions | Where-Object { [string]$_.DriveLetter -eq $letter })
        $partition=$null; $disk=$null; $status='Partial'; $reason='Unconfirmed physical mapping'
        if ($p.Count -eq 1) {
            $partition=$p[0].PartitionNumber
            $d=@($Disks | Where-Object { $_.Number -eq $p[0].DiskNumber })
            if ($p[0].IsOffline -or ($d.Count -eq 1 -and $d[0].IsOffline)) {
                $status='Offline'; $reason='Partition or device offline'
            } elseif ($d.Count -eq 1 -and $d[0].UniqueId -and $d[0].BusType -in 1,2,3,4,5,6,7,10,11,12,13,17,18,19 -and
                @($Disks | Where-Object UniqueId -eq $d[0].UniqueId).Count -eq 1) {
                $disk=Get-StewardPrivateId $d[0].UniqueId
                if ($v.UniqueId) {$status='Observed';$reason=''}
            }
        }
        $free=if ($status -ne 'Offline') {$v.SizeRemaining}
        [pscustomobject]@{
            Drive=($letter+':'); VolumeId=(Get-StewardPrivateId $v.UniqueId); DiskId=$disk
            Partition=$partition; FreeBytes=$free; SizeBytes=$v.Size; Status=$status; Reason=$reason
        }
    }
}

function Get-StewardVolumeData {
    # Only issue targeted local queries. Never probe excluded roots, remote paths or absent letters.
    $argsCim=@{ Namespace='root/Microsoft/Windows/Storage'; OperationTimeoutSec=5; ErrorAction='Stop' }
    $volumes=@(); $parts=@(); $disks=@()
    foreach ($name in (Get-CangeqRoots)) {
        if ($name -notmatch '^[A-Z]:\\$') {continue}
        $drive=[IO.DriveInfo]::new($name)
        if ($drive.DriveType -notin 'Fixed','Removable') {continue}
        $letter=$name[0]
        $volume=@()
        try {
            # MSFT_* DriveLetter uses CimType Char16. Some providers require the numeric form.
            foreach ($predicate in "DriveLetter = '$letter'","DriveLetter = $([int]$letter)") {
                try {
                    $volume=@(Get-CimInstance @argsCim -ClassName MSFT_Volume -Filter $predicate -Property DriveLetter,UniqueId,Size,SizeRemaining)
                    if (!$volume.Count) {continue}
                    $part=@(Get-CimInstance @argsCim -ClassName MSFT_Partition -Filter $predicate -Property DriveLetter,DiskNumber,PartitionNumber,IsOffline)
                    $volumes+=$volume; $parts+=$part
                    break
                } catch {
                    if ($predicate.Contains("'")) {continue}
                    throw
                }
            }
            if (!$volume.Count) {throw 'No volume mapping.'}
        } catch {
            $state=Get-StewardObservationFailure $_
            [pscustomobject]@{Drive=$name.Substring(0,2);VolumeId=$null;DiskId=$null;Partition=$null;FreeBytes=$null;SizeBytes=$null;Status=$state;Reason='Volume or partition query failed'}
        }
    }
    foreach ($n in @($parts | ForEach-Object DiskNumber | Sort-Object -Unique)) {
        try {$disks+=@(Get-CimInstance @argsCim -ClassName MSFT_Disk -Filter "Number = $([int]$n)" -Property Number,IsOffline,UniqueId,BusType)}
        catch {Write-Verbose 'Device identity unavailable. Keeping volume evidence.'}
    }
    Get-StewardTopology $volumes $parts $disks
}

function Get-StewardRoles {
    # Pure layout/override readers, without the desktop settings resolver's implicit file probes.
    . (Join-Path $PSScriptRoot '../src/Whinset/01-Utilities.ps1')
    . (Join-Path $PSScriptRoot '../src/Whinset/03-Storage.ps1')
    $config=Get-WhinsetOverride 'STORAGE_CONFIG'
    $legacy=Get-WhinsetOverride 'DATA_ROOT'
    $source='Defaults'
    if (!$config -and $legacy) {
        $layout=Get-WhinsetStorageLayout -DataRoot $legacy
        $source='DATA_ROOT'
    } else {
        if (!$config) {
            $defaults=Read-StewardJson ([IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../config/genesis.json')))
            $layout=Get-WhinsetStorageLayout -Storage $defaults.Storage
            foreach ($candidate in 'settings.json','storage.json') {
                $file="$($layout.State)\$candidate"
                $probe=Get-StewardPathState $file -File
                if ($probe -in 'Missing','Offline') {continue}
                if ($probe -ne 'Observed') {throw "Unavailable managed configuration ($probe)"}
                $config=$file
                break
            }
        }
        if ($config) {
            if ($config -match '[\\/](?:sessions|archived_sessions)(?:[\\/]|$)') {throw 'Excluded configuration path.'}
            if ($config -match '[\\/]storage\.json$') {
                $current=$config.Substring(0,$config.Length-12)+'settings.json'
                $probe=Get-StewardPathState $current -File
                if ($probe -eq 'Observed') {$config=$current}
                elseif ($probe -ne 'Missing') {throw "Unavailable managed configuration ($probe)"}
            }
            $saved=Read-StewardJson $config
            $layout=Get-WhinsetStorageLayout -Storage (Get-WhinsetStorageValue $saved Storage $saved)
            $source='ManagedSettings'
        }
    }
    foreach ($key in $layout.Roots.PSObject.Properties) {
        Get-StewardLocationRow Role $key.Name $key.Value $source Effective
    }
    foreach ($bound in $layout.Bindings) {
        New-StewardObservation Binding ($bound.DriveLetter+':') (Get-StewardPrivateId $bound.VolumeUniqueId) $source Expected
    }
}

function Get-StewardRegistryRows($Hive,$Path,$Kind,$Scope) {
    $reg=$Hive.OpenSubKey($Path,$false)
    if (!$reg) {return}
    try {
        if ($Kind -eq 'Startup') {
            foreach ($name in $reg.GetValueNames()) {
                # Avoid capturing command lines, which can contain credentials.
                $label=if ($name) {$name} else {'(default)'}
                New-StewardObservation Startup $label (Get-StewardPrivateId $reg.GetValue($name,'',1)) $Path $Scope
            }
            return
        }
        $count=0
        foreach ($id in $reg.GetSubKeyNames()) {
            if (++$count -gt 4096) {throw 'SourceLimit'}
            if ($Kind -eq 'Appx') {
                if ($id -match '^(.+?)_(\d+\.\d+\.\d+\.\d+)_(.+)$') {
                    New-StewardObservation Software ($Matches[1]+'_'+$Matches[3]) $Matches[2] Appx $Scope
                }
                continue
            }
            $key=$reg.OpenSubKey($id,$false)
            if (!$key) {continue}
            try {
                if ($Kind -eq 'WSL') {
                    $name=$key.GetValue('DistributionName')
                    if (!$name) {continue}
                    $base=[string]$key.GetValue('BasePath','',1) -replace '^\\\\\?\\(?=[a-z]:\\)',''
                    Get-StewardLocationRow WSL $name $base Lxss User
                    if ($key.GetValue('Version') -eq 2) {
                        $vhd=$key.GetValue('VhdFileName','ext4.vhdx',1)
                        Get-StewardLocationRow VirtualDisk $name "$base\$vhd" Lxss User -File
                    }
                } else {
                    $name=$key.GetValue('DisplayName','',1)
                    if (!$name) {continue}
                    $version=$key.GetValue('DisplayVersion',$null,1)
                    $registration=New-StewardObservation Software $name $version $Kind $Scope
                    $record=$key.GetValue('WinGetPackageIdentifier','',1)
                    $registration | Add-Member NoteProperty PackageId $record
                    if (!$version) {$registration.Status='Partial';$registration.Reason='No registered version'}
                    $registration
                }
            } finally {$key.Dispose()}
        }
    } finally {$reg.Dispose()}
}

function Get-StewardStartupFolders {
    foreach ($kind in 'Startup','CommonStartup') {
        $path=[Environment]::GetFolderPath($kind,'DoNotVerify')
        if (!$path) {continue}
        $state=Get-StewardPathState $path
        if ($state -ne 'Observed') {
            New-StewardObservation Folder $kind $path StartupFolder $kind $state 'Cannot list startup folder'
            continue
        }
        $count=0
        foreach ($entry in [IO.DirectoryInfo]::new($path).EnumerateFileSystemInfos()) {
            if (++$count -gt 512) {throw 'SourceLimit'}
            if ($entry.Attributes -band 0x541400) {
                New-StewardObservation Startup $entry.Name $null StartupFolder $kind Partial 'Link or cloud placeholder'
                continue
            }
            # Do not resolve shell links or inspect the command line.
            New-StewardObservation Startup $entry.Name $entry.LastWriteTimeUtc.Ticks StartupFolder $kind
        }
    }
}

function Get-StewardSoftwareRows {
    $catalog=Read-StewardJson ([IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../config/packages.json')))
    $rules=@($catalog.Packages | Where-Object { $_.Deployment.Discovery -and $_.Deployment.Discovery.Registry })
    foreach ($item in @(
        Get-StewardRegistryRows ([Microsoft.Win32.Registry]::CurrentUser) 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall' Uninstall User
        Get-StewardRegistryRows ([Microsoft.Win32.Registry]::LocalMachine) 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall' Uninstall Machine
        Get-StewardRegistryRows ([Microsoft.Win32.Registry]::LocalMachine) 'SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall' Uninstall32 Machine
    )) {
        $candidates=foreach ($rule in $rules) {
            if ($item.Key -match $rule.Deployment.Discovery.Registry) { "$($rule.Source):$($rule.Id)" }
        }
        $item | Add-Member NoteProperty CatalogHints @($candidates)
        $item
    }
}

function Get-StewardRuntimeRows($Machine,$User,$Process) {
    $paths=@{Machine=$Machine; User=$User; Process=$Process}
    $known=@{}
    foreach ($scope in 'Machine','User','Process') {
        $index=0
        foreach ($entry in $paths[$scope] -split ';') {
            if (!$entry) {continue}
            New-StewardObservation Path "$index" $entry PATH $scope
            $index++
        }
    }
    foreach ($scope in 'Process','Persistent') {
        $path=if ($scope -eq 'Persistent') {"$Machine;$User"} else {$Process}
        $found=@{}
        $incomplete=$false
        foreach ($entry in $path -split ';') {
            if (!$entry) {continue}
            $folder=$entry.Trim().Trim('"').TrimEnd('\')
            if (!$known.ContainsKey($folder)) {
                $state=Get-StewardPathState $folder
                $hits=@()
                if ($state -eq 'Observed') {
                    foreach ($tool in 'node','python','git','fnm','uv','nvm','conda','pyenv','volta','rustup') {
                        $candidate="$folder\$tool.exe"
                        $probe=Get-StewardPathState $candidate -File
                        if ($probe -eq 'Observed') {$hits+=$tool}
                        elseif ($probe -ne 'Missing') {$state='Partial'}
                    }
                }
                $known[$folder]=@{State=$state;Hits=$hits}
            }
            if ($known[$folder].State -notin 'Observed','Missing') {$incomplete=$true}
            foreach ($tool in $known[$folder].Hits) {
                if ($found[$tool]) {continue}
                $found[$tool]=$true
                $kind=if ($tool -in 'node','python','git') {'Resolution'} else {'Manager'}
                $state=if ($incomplete) {'Partial'} else {'Observed'}
                New-StewardObservation $kind $tool "$folder\$tool.exe" PATH $scope $state 'First visible EXE candidate only. Shell not started.'
            }
        }
        foreach ($tool in 'node','python','git') {
            if (!$found[$tool]) {
                $state=if ($incomplete) {'Partial'} else {'Missing'}
                New-StewardObservation Resolution $tool $null PATH $scope $state 'No visible EXE. Shims, aliases and profiles not evaluated.'
            }
        }
    }
    New-StewardObservation Resolution InteractiveShell $null PATH Terminal NotRun 'Verify in a normal terminal after sign-in.'
}

function Get-StewardFolderRows {
    $key=[Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders',$false)
    if (!$key) {throw 'Missing'}
    try {
        foreach ($name in 'Desktop','Personal','My Pictures','My Music','My Video','Favorites','{374DE290-123F-4565-9164-39C4925E467B}','AppData','Local AppData','Startup') {
            $value=$key.GetValue($name)
            if ($value) {Get-StewardLocationRow Folder $name $value UserShellFolders User}
        }
    } finally {$key.Dispose()}
}

function Get-StewardPointerRows {
    foreach ($target in 'Machine','User','Process') {
        foreach ($prefix in 'CANGEQ','WHINSET') {
            foreach ($name in 'STORAGE_CONFIG','DATA_ROOT','INSTALL_ROOT','STATE_ROOT','LEGACY_STATE_ROOT','SESSION_LOG_ROOT') {
                $key=$prefix+'_'+$name
                $path=[Environment]::GetEnvironmentVariable($key,$target)
                if ($path) {Get-StewardLocationRow Pointer $key $path Environment $target -File:($name -eq 'STORAGE_CONFIG')}
            }
        }
    }
}

function Add-StewardSource($Data,$Name,[scriptblock]$Read) {
    $start=$Data.Rows.Count
    $status='Observed'; $reason=''
    try {
        & $Read | ForEach-Object { $Data.Rows.Add($_) }
        if ($start -eq $Data.Rows.Count) {$status='Missing'; $reason='No visible records'}
        for ($i=$start;$i -lt $Data.Rows.Count;$i++) {
            if ($Data.Rows[$i].Status -notin 'Observed','Missing') {
                $status='Partial'; $reason='See individual observation states.'; break
            }
        }
    } catch {
        $status=Get-StewardObservationFailure $_
        $reason=$status+': '+$_.Exception.GetBaseException().GetType().Name
        if ($start -lt $Data.Rows.Count) {$status='Partial'}
    }
    $count=if ($start -lt $Data.Rows.Count -or $status -in 'Observed','Missing') {$Data.Rows.Count-$start}
    $Data.Sources.Add([pscustomobject]@{Name=$Name;Status=$status;Count=$count;Reason=$reason})
}

function Invoke-StewardInspect([hashtable]$Options) {
    $scope=[string]$Options['Action']
    if (!$scope) {$scope='all'}
    $available='storage','workspace','software','runtimes','startup'
    if ($scope -ne 'all' -and $scope -notin $available) {throw 'Unknown inspection scope.'}
    $started=[datetime]::UtcNow.ToString('o')
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
    try {
        $admin=[Security.Principal.WindowsPrincipal]::new($identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } finally {$identity.Dispose()}
    $privilege=if ($admin) {'Administrator'} else {'Standard'}
    $data=@{Rows=[Collections.Generic.List[object]]::new();Sources=[Collections.Generic.List[object]]::new();Volumes=@()}
    if ($scope -in 'all','storage') {
        Add-StewardSource $data 'Volumes' {
            $data.Volumes=@(Get-StewardVolumeData)
            foreach ($v in $data.Volumes) {
                New-StewardObservation Volume $v.Drive $v.VolumeId Storage Machine $v.Status $v.Reason
                New-StewardObservation Disk $v.Drive $v.DiskId Storage Machine $v.Status $v.Reason
            }
        }
    }
    if ($scope -in 'all','storage','workspace') {
        Add-StewardSource $data Roles { Get-StewardRoles }
        Add-StewardSource $data Folders { Get-StewardFolderRows }
        Add-StewardSource $data WSL { Get-StewardRegistryRows ([Microsoft.Win32.Registry]::CurrentUser) 'SOFTWARE\Microsoft\Windows\CurrentVersion\Lxss' WSL User }
        Add-StewardSource $data Pointers { Get-StewardPointerRows }
    }
    if ($scope -in 'all','software') {
        Add-StewardSource $data Uninstall { Get-StewardSoftwareRows }
        Add-StewardSource $data Appx {
            Get-StewardRegistryRows ([Microsoft.Win32.Registry]::CurrentUser) 'Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\Repository\Packages' Appx User
        }
        foreach ($group in @($data.Rows | Where-Object Kind -eq 'Software' | Group-Object Key)) {
            if ($group.Count -le 1) {continue}
            foreach ($item in $group.Group) {
                $item.Status='Partial'
                $item.Reason='Overlapping name or registration. Compare source, scope, package identity and version.'
            }
        }
    }
    if ($scope -in 'all','runtimes') {
        Add-StewardSource $data Runtimes {
            Get-StewardRuntimeRows ([Environment]::GetEnvironmentVariable('PATH','Machine')) ([Environment]::GetEnvironmentVariable('PATH','User')) $env:PATH
        }
    }
    if ($scope -in 'all','startup') {
        foreach ($kind in 'Run','RunOnce') {
            $path="Software\Microsoft\Windows\CurrentVersion\$kind"
            Add-StewardSource $data "User$kind" { Get-StewardRegistryRows ([Microsoft.Win32.Registry]::CurrentUser) $path Startup User }
            Add-StewardSource $data "Machine$kind" { Get-StewardRegistryRows ([Microsoft.Win32.Registry]::LocalMachine) $path Startup Machine }
        }
        Add-StewardSource $data StartupFolders {Get-StewardStartupFolders}
        Add-StewardSource $data Tasks {
            Get-CimInstance -Namespace 'root/Microsoft/Windows/TaskScheduler' -ClassName MSFT_ScheduledTask -Property TaskPath,TaskName,State -OperationTimeoutSec 5 -ErrorAction Stop |
                ForEach-Object {New-StewardObservation Task ($_.TaskPath+$_.TaskName) ([string]$_.State) TaskScheduler Visible}
        }
    }
    $outside=@($data.Rows | Where-Object { $_.Kind -in 'Folder','Role','WSL' -and $_.Status -eq 'Observed' } | ForEach-Object Value)
    $issues=@($data.Rows | Where-Object Status -ne 'Observed').Count
    $share=[bool]$Options['Share']
    $rows=$data.Rows.ToArray()
    if ($share) {
        $rows=@(foreach ($s in $data.Sources) {New-StewardObservation Source $s.Name $s.Count Local Visible $s.Status $s.Reason})
        $data.Volumes=@()
        $privilege=$null
    }
    $systemDrive=if (!$share) {$env:SystemDrive}
    $summary=@($data.Sources | ForEach-Object {"$($_.Name) $($_.Status) $($_.Count)"}) -join ', '
    [pscustomobject][ordered]@{
        Schema='cangeq.inspect/1'; CollectorVersion=1; StartedUtc=$started; EndedUtc=[datetime]::UtcNow.ToString('o')
        Privilege=$privilege; Scope=$scope.ToLowerInvariant(); Share=$share; SystemDrive=$systemDrive
        Sources=$data.Sources.ToArray(); Volumes=$data.Volumes; Rows=$rows
        Exclusions=@('Excluded or unbound volumes','Network paths','Links and cloud content','Executable tests','Shell profiles','Unselected scopes')
        Units='bytes, registration records'; Network='Offline'; OutsideRoots=$outside
        Summary="$summary. $issues observations need review. Counts describe source records. Names may overlap."
    }
}
