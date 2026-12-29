# Release tooling only. The runtime product version lives in src/Whinset/00-Constants.ps1.
function ConvertFrom-CangeqTag {
    param([Parameter(Mandatory)][string]$Tag, [switch]$AllowLegacy)
    $pattern = '\Av(?<core>[2-9][0-9]{3}\.(?:[1-9]|1[0-2])\.(?:0|[1-9][0-9]*))(?:-(?<channel>beta|rc)\.(?<serial>[1-9][0-9]*))?\z'
    if ($AllowLegacy -and $Tag -cmatch '\Av(?<core>[23]\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*))(?:-(?<channel>alpha|beta|rc|reinstall)\.(?<serial>[1-9][0-9]*))?\z') {
        $legacy = $true
    } elseif ($Tag -cmatch $pattern) {
        $legacy = $false
    } else {
        throw "Expected vYYYY.M.MICRO with optional -beta.N or -rc.N: $Tag"
    }
    $core = [version]$Matches.core
    $channel = if ($Matches['channel']) { $Matches['channel'] } else { 'stable' }
    [pscustomobject]@{
        Tag = $Tag
        Core = $core
        Channel = $channel
        Serial = [int]$Matches['serial']
        Legacy = $legacy
        Prerelease = $channel -ne 'stable'
    }
}

function Compare-CangeqTag {
    param([Parameter(Mandatory)][string]$Left, [Parameter(Mandatory)][string]$Right)
    $a = ConvertFrom-CangeqTag $Left -AllowLegacy
    $b = ConvertFrom-CangeqTag $Right -AllowLegacy
    $order = $a.Core.CompareTo($b.Core)
    if ($order) { return $order }
    $rank = @{reinstall=0; alpha=1; beta=2; rc=3; stable=4}
    $order = $rank[$a.Channel].CompareTo($rank[$b.Channel])
    if ($order) { return $order }
    return $a.Serial.CompareTo($b.Serial)
}

# Apply UTC date and sequence constraints only at publication. Older source
# snapshots must remain reproducible after the calendar turns.
function Assert-CangeqPublication {
    param(
        [Parameter(Mandatory)][string]$Tag,
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$ReleasedTags,
        [datetimeoffset]$Now = [datetimeoffset]::UtcNow
    )
    $target = ConvertFrom-CangeqTag $Tag
    $utc = $Now.UtcDateTime
    if ($target.Core.Major -ne $utc.Year -or $target.Core.Minor -ne $utc.Month) {
        throw 'The UTC release month changed. Renumber the candidate, rebuild and repeat verification.'
    }
    $nextMicro = 0
    $nextSerial = 1
    foreach ($prior in $ReleasedTags) {
        if ($prior -ceq $Tag) { throw "Release already exists: $Tag" }
        if ($prior -cnotmatch '\Av[0-9]{4}\.') { continue } # Published SemVer history.
        $previous = ConvertFrom-CangeqTag $prior
        if ((Compare-CangeqTag $prior $Tag) -ge 0) { throw "Release must be newer than $prior." }
        if ($previous.Core.Major -ne $utc.Year -or $previous.Core.Minor -ne $utc.Month) { continue }
        if (-not $previous.Prerelease) {
            $nextMicro = [Math]::Max($nextMicro, $previous.Core.Build + 1)
        } elseif ($previous.Core -eq $target.Core -and $previous.Channel -eq $target.Channel) {
            $nextSerial = [Math]::Max($nextSerial, $previous.Serial + 1)
        }
    }
    if ($target.Core.Build -ne $nextMicro) { throw "The next monthly revision must be $nextMicro." }
    if ($target.Prerelease -and $target.Serial -ne $nextSerial) { throw "The next $($target.Channel) serial must be $nextSerial." }
}

function Get-CangeqArchiveName {
    param([Parameter(Mandatory)][string]$Tag, [string]$AssetSuffix = '')
    $version = ConvertFrom-CangeqTag $Tag -AllowLegacy
    if ($AssetSuffix -cnotmatch '\A(?:-[A-Za-z0-9]+(?:[.-][A-Za-z0-9]+)*)?\z') { throw 'Invalid release asset suffix.' }
    if (-not $version.Legacy -and $AssetSuffix -match '\A-(?:beta|rc)\.') { throw 'An asset suffix cannot change the release channel.' }
    $brand = if ($version.Legacy) { 'Whinset' } else { 'cangeq' }
    return "$brand-$Tag$AssetSuffix.zip"
}

function Assert-CangeqSourceVersion {
    param([Parameter(Mandatory)][string]$Root, [Parameter(Mandatory)][string]$Tag)
    . (Join-Path $Root 'src/Whinset/00-Constants.ps1')
    if ($Tag -cne ('v' + $script:WhinsetVersion)) {
        throw 'The archive version must match the current source version; published release identities cannot be reused for modified files.'
    }
    $version = ConvertFrom-CangeqTag $Tag
    $module = Import-PowerShellDataFile -LiteralPath (Join-Path $Root 'src/Whinset.psd1')
    if ($module.ModuleVersion -cne $version.Core.ToString()) { throw 'ModuleVersion must equal the numeric product version.' }
    $catalog = Get-Content -LiteralPath (Join-Path $Root 'config/packages.json') -Encoding UTF8 -Raw | ConvertFrom-Json
    $foundation = Get-Content -LiteralPath (Join-Path $Root 'config/foundation.json') -Encoding UTF8 -Raw | ConvertFrom-Json
    if ($catalog.CatalogVersion -cne $script:WhinsetVersion -or $foundation.Version -cne $script:WhinsetVersion) {
        throw 'The catalog and foundation product versions must match the full source version.'
    }
}
