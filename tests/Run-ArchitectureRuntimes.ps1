#requires -Version 7.0
$ErrorActionPreference='Stop'
if ($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted') { throw 'Disposable hosted runners only.' }
$repo=Split-Path $PSScriptRoot -Parent
$root="D:\cq-$env:GITHUB_RUN_ID-$env:GITHUB_RUN_ATTEMPT"
if (Test-Path -LiteralPath $root) { throw 'Use a fresh working directory.' }
[void][IO.Directory]::CreateDirectory($root)
$module=Import-Module "$repo\src\Whinset.psd1" -PassThru
& $module {
    param($repo,$root)
    $argsPlan=@{CatalogPath="$repo\config\packages.json";Profile='Custom';Package=@('fnm','uv');DataRoot=$root;Offline=$true}
    $tools=New-WhinsetPlan @argsPlan
    if ($tools.Operations.Kind -contains 'config-fnm' -or $tools.Operations.Kind -contains 'config-uv') {throw 'Unexpected runtime in tools-only plan.'}
    $plan=New-WhinsetPlan @argsPlan -ConfigureEnvironment -NodeVersion 24 -PnpmVersion 12.31.0 -PythonVersion 3.13
    $other=New-WhinsetPlan @argsPlan -ConfigureEnvironment -NodeVersion 24 -PythonVersion 3.13
    if ((Get-WhinsetReviewHash $plan) -eq (Get-WhinsetReviewHash $other) -or $plan.Operations.Kind -notcontains 'config-fnm' -or $plan.Operations.Kind -notcontains 'config-uv') { throw 'Runtime choices missing from review.' }
    # Component exercise on Server. Never submit the blocked deployment plan.
    if ($plan.Environment.ProductType -ne 1 -and ($plan.Blockers -join ' ') -notmatch 'Windows 11') { throw 'Client protection missing.' }
    foreach ($key in 'fnm','uv') {
        $id=($plan.Operations|Where-Object Id -eq "package:$key").PackageId
        $destination=Get-WhinsetPackageLocation $key (Get-WhinsetPlanStorage $plan)
        winget install --exact --id $id --source winget --scope user --location $destination --disable-interactivity --accept-source-agreements --accept-package-agreements
        if ($LASTEXITCODE) {throw "$id install failed"}
    }
    $storage=Invoke-WhinsetStorageOperation $plan
    if ($storage.Status -ne 'Succeeded') { throw $storage.Error }
    for ($i=0; $i -lt 2; $i++) {
        $node=Invoke-WhinsetFnmOperation $plan
        if ($node.Status -ne 'Succeeded') {throw $node.Error}
        $python=Invoke-WhinsetManagedPythonOperation $plan
        if ($python.Status -ne 'Succeeded') {throw $python.Error}
        $current=[Environment]::GetEnvironmentVariable('Path','User')
        $expect=if ($i) {'Existing'} else {'Installed'}
        Write-Output "Round $i Node $($node.InstallationStatus) npm $($node.RecoveryData.Npm) pnpm $($node.RecoveryData.PnpmStatus) Python $($python.InstallationStatus)"
        if ($node.InstallationStatus -ne $expect -or $python.InstallationStatus -ne $expect -or $node.RecoveryData.PnpmStatus -ne $expect) { throw 'Unexpected runtime reuse.' }
        if ($i -and $current -cne $prior) { throw 'Persistent PATH differs on repeat.' }
        if ($current -match 'fnm_multishells') { throw 'Temporary fnm link persisted.' }
        $prior=$current
    }
    $proof="$root\Tools\pnpm\12.31.0\pnpm.sha256"
    $original=[IO.File]::ReadAllText($proof)
    try {
        [IO.File]::WriteAllText($proof,'incorrect')
        $blocked=Invoke-WhinsetFnmOperation $plan
        if ($blocked.Status -ne 'Failed' -or $blocked.Error -notmatch 'executable changed') { throw 'Changed pnpm accepted.' }
    } finally { [IO.File]::WriteAllText($proof,$original) }
} $repo $root
$pwsh=(Get-Command pwsh.exe).Source
# Keep normal precedence in the first probe. Hosted runners have machine-wide
# Node/Python. Exercise the managed entries separately in an isolated child.
$env:Path=[Environment]::GetEnvironmentVariable('Path','Machine')+';'+[Environment]::GetEnvironmentVariable('Path','User')
$env:FNM_MULTISHELL_PATH=$null
Set-Location -LiteralPath $root
& $pwsh -NoProfile -Command "& '$repo\scripts\Test-DeveloperTerminal.ps1' -Tools git,gh,pwsh,fnm,node,npm,pnpm,uv,python,dotnet,codex -CheckVersions | Format-List Tool,Path,Version,Status,Elevated"
if ($LASTEXITCODE) {throw 'Diagnostic process failed.'}
$env:Path=[Environment]::GetEnvironmentVariable('Path','User')+';'+[Environment]::GetEnvironmentVariable('Path','Machine')
& $pwsh -NoProfile -Command {
    $ErrorActionPreference='Stop'
    if ((node --version) -notmatch '^v24\.' -or (npm.cmd --version) -notmatch '^\d+\.' -or (pnpm --version) -ne '12.31.0' -or (python --version) -notmatch '3\.13\.') {throw 'Managed release mismatch.'}
    python -I -m venv --without-pip py
    if ($LASTEXITCODE) {throw 'venv'}
    & .\py\Scripts\python.exe -I -c 'import sys; assert sys.prefix != sys.base_prefix'
    if ($LASTEXITCODE) {throw 'venv isolation'}
    [IO.File]::WriteAllText("$PWD\package.json",'{"private":true,"scripts":{"check":"node hello.js"}}')
    [IO.File]::WriteAllText("$PWD\hello.js","require('node:fs').writeFileSync('ok.txt','verified')")
    pnpm run check
    if ($LASTEXITCODE -or (Get-Content ./ok.txt) -cne 'verified') {throw 'pnpm build'}
    Write-Output 'Managed PATH component checks passed. Ordinary Windows 11 terminal NOT RUN.'
}
if ($LASTEXITCODE) { throw 'Isolated runtime process failed.' }
