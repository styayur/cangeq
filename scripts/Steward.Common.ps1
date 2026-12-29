#requires -Version 5.1
. (Join-Path $PSScriptRoot '../src/Whinset/00-Access.ps1')
# Local, literal, existing parents only. Never consult a provider or expand variables.
function Resolve-StewardPath {
    param([string]$Path, [switch]$Directory, [switch]$NewFile, [string[]]$Outside)
    if ($Directory) { $Path = $Path.TrimEnd('\','/') }
    if ($Path -notmatch '\A[A-Z]:[\\/].+' -or $Path.Substring(3) -match '[:*?"<>|\x00-\x1f]' -or
        ($NewFile -and $Path -notmatch '\.json\z')) { throw 'Use a full local path on a healthy volume. New reports require .json.' }
    Assert-CangeqAccess $Path
    $parts = $Path.Substring(3) -split '[\\/]'
    foreach ($part in $parts) {
        if (!$part -or $part -match '[ .]$|~[0-9]|^(CON|PRN|AUX|NUL|COM[1-9¹²³]|LPT[1-9¹²³])(\.|$)') { throw 'Unsafe path component.' }
    }
    if (($NewFile -and $parts -contains '.git') -or $parts -contains 'sessions' -or $parts -contains 'archived_sessions') {
        throw 'Session directories and metadata destinations are excluded.'
    }
    $full = [IO.Path]::GetFullPath($Path)
    foreach ($boundary in $Outside) {
        if (!$boundary) { continue }
        if ($boundary -notmatch '\A[A-Z]:[\\/]' -or $boundary.Substring(3) -match '[:*?"<>|\x00-\x1f]|~[0-9]|(^|[\\/])\.{1,2}([\\/]|$)') {
            throw 'Unsupported scope boundary.'
        }
        $prefix = [IO.Path]::GetFullPath($boundary).TrimEnd('\') + '\'
        if ($full.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)) { throw 'Write outside inspected directories.' }
    }
    $drive = [IO.DriveInfo]::new($full.Substring(0,3))
    if ($drive.DriveType -notin 'Fixed','Removable','Ram' -or !$drive.IsReady) { throw 'Volume unavailable.' }
    $cursor = $drive.Name
    for ($i=0; $i -lt $parts.Length; ++$i) {
        $cursor = [IO.Path]::Combine($cursor,$parts[$i])
        $last = $i -eq $parts.Length-1
        if ($last -and $NewFile) {
            if ([IO.File]::Exists($cursor) -or [IO.Directory]::Exists($cursor)) { throw 'Choose a new file.' }
            break
        }
        $attributes = [IO.File]::GetAttributes($cursor)
        if ($attributes -band 0x541400) { throw 'Links, offline files and recall placeholders are excluded.' }
        if ([bool]($attributes -band [IO.FileAttributes]::Directory) -ne (!$last -or $Directory)) { throw 'Unexpected file or directory.' }
    }
    return $full
}

function ConvertFrom-StewardJson([string]$Text) {
    # Preserve ISO timestamps on newer hosts and avoid automatic local time conversion.
    if ($PSVersionTable.PSVersion -ge [version]'7.5') { return ConvertFrom-Json -InputObject $Text -DateKind String -ErrorAction Stop }
    return ConvertFrom-Json -InputObject $Text -ErrorAction Stop
}

function Read-StewardJson([string]$Path) {
    if ($Path -notmatch '\.json\z') { throw 'Expected a JSON document.' }
    $file = Resolve-StewardPath $Path
    $stream = [IO.File]::Open($file,'Open','Read','Read')
    try {
        if ($stream.Length -gt 32MB) { throw 'Input exceeds 32 MiB.' }
        $reader = [IO.StreamReader]::new($stream,[Text.UTF8Encoding]::new($false,$true))
        try { $text = $reader.ReadToEnd() } finally { $reader.Dispose() }
    } finally { $stream.Dispose() }
    if ($text -notmatch '^\s*\{') { throw 'Expected one JSON object.' }
    ConvertFrom-StewardJson $text
}

function Write-StewardJson {
    param([string]$Path, $Value, [string[]]$Outside)
    $file = Resolve-StewardPath $Path -NewFile -Outside $Outside
    $encoded = [Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $Value -Depth 48 -Compress))
    if ($encoded.Length -gt 32MB) { throw 'Report exceeds 32 MiB. Narrow the scope.' }
    $stream = [IO.File]::Open($file,'CreateNew','Write','None')
    try { $stream.Write($encoded,0,$encoded.Length); $stream.Flush($true) } finally { $stream.Dispose() }
}
