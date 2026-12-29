#requires -Version 7.0
# Run explicitly in a fresh, trusted PowerShell session, outside existing projects.
[CmdletBinding()]
param(
    [ValidateSet('git','gh','pwsh','fnm','node','npm','pnpm','uv','python','dotnet','codex')]
    [string[]]$Tools=@('git','gh','pwsh','fnm','node','npm','pnpm','uv','python'),
    [string]$ProfilePath='',
    [string]$ExpectedDigest='',
    [switch]$CheckVersions
)
$ErrorActionPreference='Stop'
if ($env:CANGEQ_ACCESS_BINDINGS -or $env:CANGEQ_PREVIEW_ONLY) { throw 'Inspection session only.' }
$expected=@{}
if ($ProfilePath) {
    . "$PSScriptRoot\Architecture.ps1"
    $profileData=Read-CangeqProfile $ProfilePath $ExpectedDigest
    $prefs=Get-CangeqPreferences $profileData
    $groups=if ($profileData.PSObject.Properties['Groups']) { $profileData.Groups } else { 'Now','Development' }
    $selected=@(foreach ($group in $groups) { $profileData.$group })
    $names=@{PowerShell7='pwsh';GitHubCLI='gh';Git='git';fnm='fnm';uv='uv';CodexCLI='codex'}
    $Tools=@(foreach ($key in $selected) { if ($names.ContainsKey($key)) { $names[$key] } })
    if ($prefs.Configure -and 'fnm' -in $selected) {
        $Tools+=@('node','npm')
        if ($prefs.NodeVersion -ne 'auto') { $expected.node=$prefs.NodeVersion }
        if ($prefs.PnpmVersion) { $Tools+='pnpm'; $expected.pnpm=$prefs.PnpmVersion }
    }
    if ($prefs.Configure -and 'uv' -in $selected) { $Tools+='python'; $expected.python=$prefs.PythonVersion }
}
$admin=([Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$stored=@(foreach ($scope in 'Machine','User') {
    foreach ($dir in ([string][Environment]::GetEnvironmentVariable('Path',$scope)).Split(';')) { if ($dir) { $dir.Trim().Trim('"').TrimEnd('\') } }
})
foreach ($tool in $Tools) {
    $all=@(Get-Command $tool -All -ErrorAction SilentlyContinue)
    $found=$all|Select-Object -First 1
    $resolved=if ($found) { $found.Source } else { '' }
    $version='';$status='Missing'
    if ($found) {
        $status='Inspect override'
        if ($found.CommandType -in 'Application','ExternalScript') {
            $directory=[IO.Path]::GetDirectoryName($resolved)
            $status=if ($directory -notin $stored) { 'Session only' } else { 'Review path' }
            if ($CheckVersions -and $status -eq 'Review path') {
                $argument=if ($tool -eq 'dotnet') {'--list-sdks'} else {'--version'}
                try {
                    $version=(& $found.Path $argument 2>&1 | Out-String).Trim()
                    $status=if ($LASTEXITCODE -eq 0 -and $version -match '[0-9]+\.[0-9]+') { 'Reported' } else { 'Check version or SDK' }
                    if ($status -eq 'Reported' -and $expected[$tool] -and $version -notmatch ('^(?:v|Python )?'+[regex]::Escape($expected[$tool])+'(?:\.|\s|\z)')) { $status='Version mismatch' }
                } catch { $status='Command failed' }
            }
        }
    }
    [pscustomobject]@{Tool=$tool;Path=$resolved;Expected=$expected[$tool];Version=$version;Status=$status;Elevated=$admin;Candidates=@($all|ForEach-Object Path|Where-Object {$_}|Select-Object -Unique)}
}
