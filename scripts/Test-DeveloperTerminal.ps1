#requires -Version 7.0
# Run explicitly in a fresh, trusted PowerShell session, outside existing projects.
[CmdletBinding()]
param(
    [ValidateSet('git','gh','pwsh','fnm','node','npm','pnpm','uv','python','dotnet','codex')]
    [string[]]$Tools=@('git','gh','pwsh','fnm','node','npm','pnpm','uv','python'),
    [switch]$CheckVersions
)
$ErrorActionPreference='Stop'
if ($env:CANGEQ_ACCESS_BINDINGS -or $env:CANGEQ_PREVIEW_ONLY) { throw 'Inspection session only.' }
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
            $directory=[IO.Path]::GetDirectoryName(${resolved})
            $status=if ($directory -notin $stored) { 'Session only' } else { 'Review path' }
            if ($CheckVersions -and $status -eq 'Review path') {
                $argument=if ($tool -eq 'dotnet') {'--list-sdks'} else {'--version'}
                try {
                    $version=(& $found.Path $argument 2>&1 | Out-String).Trim()
                    $status=if ($LASTEXITCODE -eq 0 -and $version -match '[0-9]+\.[0-9]+') { 'Reported' } else { 'Check version or SDK' }
                } catch { $status='Command failed' }
            }
        }
    }
    [pscustomobject]@{Tool=$tool;Path=$found.Path;Version=$version;Status=$status;Elevated=$admin;Candidates=@($all|ForEach-Object Path|Where-Object {$_}|Select-Object -Unique)}
}
