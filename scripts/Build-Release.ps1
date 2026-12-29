param(
    [Parameter(Mandatory)][string]$Version,
    [string]$OutputDirectory = '',
    [string]$AssetSuffix = '',
    [switch]$LocalBundle,
    [switch]$WriteBootstrap,
    [switch]$VerifyBootstrap
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'src/Configuration.ps1')
. (Join-Path $root 'src/SetupNewPC.Core.ps1')
. (Join-Path $root 'src/Whinset/01-Utilities.ps1')
. (Join-Path $root 'scripts/Bootstrap.ps1')
Assert-CangeqSourceVersion -Root $root -Tag $Version
$release = ConvertFrom-CangeqTag $Version
$archiveName = Get-CangeqArchiveName -Tag $Version -AssetSuffix $AssetSuffix
if ($LocalBundle -and ($WriteBootstrap -or $VerifyBootstrap)) { throw 'LocalBundle does not publish or change a remote bootstrap. Do not combine it with bootstrap options.' }
if (-not $OutputDirectory) { $OutputDirectory = Join-Path ([IO.Path]::GetTempPath()) ('cangeq-release-' + [guid]::NewGuid().ToString('N')) }
# Never collect an earlier build into the payload or overwrite existing evidence.
$OutputDirectory = Resolve-WhinsetAbsolutePath -Path $OutputDirectory
$directory = [IO.DirectoryInfo]::new($OutputDirectory)
while ($directory) {
    if ($directory.FullName.TrimEnd([char[]]'\/') -eq $root.TrimEnd([char[]]'\/')) { throw 'Use an output directory outside the source tree.' }
    if ($directory.Exists -and ($directory.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw 'A release directory must not traverse a reparse point.'
    }
    $directory = $directory.Parent
}
[void][IO.Directory]::CreateDirectory($OutputDirectory)
if (Get-ChildItem -LiteralPath $OutputDirectory -Force | Select-Object -First 1) {
    throw 'Use an empty release directory to preserve earlier assets.'
}
$stagingRoot = Join-Path ([IO.Path]::GetTempPath()) ('cangeq-stage-' + [guid]::NewGuid().ToString('N'))
$stage = Join-Path $stagingRoot 'payload'
New-Item -ItemType Directory -Path $stage -Force | Out-Null
try {
    foreach ($file in @('cangeq.ps1','cangeq.cmd','cangeq.sh','cangeq.nu','Start-cangeq.cmd','Prepare-cangeq.cmd','cangeq-GUI.cmd','whinset.ps1','whinset.cmd','whinset.sh','whinset.nu','Run.bat','Start-Whinset.cmd','Prepare-Whinset.cmd','Open-DevShell.cmd','START-HERE.zh-CN.txt','README.md','README.zh-CN.md','CHANGELOG.md','VALIDATION.md','LICENSE','CONTRIBUTING.md','SECURITY.md','AGENTS.md','index.html','404.html','.nojekyll','Setupnewpc.ps1','SetupNewPC_Optimized.ps1','Install-Applications.WithConfirmation.ps1','Whinset-GUI.cmd')) {
        $source = Join-Path $root $file
        if (Test-Path -LiteralPath $source) { Copy-Item -LiteralPath $source -Destination (Join-Path $stage $file) -Force }
    }
    # Local overrides can sit next to the shipped configuration.
    $configStage = New-Item -ItemType Directory -Path (Join-Path $stage 'config')
    foreach ($file in @('foundation.json','genesis.json','packages.json','reinstall.json','settings.schema.json','workspace-layout.json','workspace.schema.json')) {
        Copy-Item -LiteralPath (Join-Path $root "config/$file") -Destination $configStage.FullName
    }
    foreach ($directory in @('src','examples','tests','legacy','bootstrap','scripts','.github','ui')) {
        $source = Join-Path $root $directory
        if (Test-Path -LiteralPath $source) { Copy-Item -LiteralPath $source -Destination (Join-Path $stage $directory) -Recurse -Force }
    }
    # Ship one current guide and its evidence. Historical material remains in
    # the repository instead of competing with the current startup instructions.
    $docsStage = Join-Path $stage 'docs'
    New-Item -ItemType Directory -Path $docsStage -Force | Out-Null
    foreach ($name in @('stewardship.md','day-of.md','inspect-storage.md','projects-tasks.md','source-preflight.md','cangeq.md','README.zh-CN.md','GENESIS.zh-CN.md','FOUNDATION.zh-CN.md','CHANGES-light.md','cli.md','interface-contract.md','security-model.md','configuration.md','operations.md','package-resolution.md','recovery.md','shell-compatibility.md','script-boundaries.md','bootstrap.md','gui.md','workspace.md','install-reliability.md','agent-automation.md')) {
        $source = Join-Path $root ('docs/' + $name)
        if (Test-Path -LiteralPath $source) { Copy-Item -LiteralPath $source -Destination (Join-Path $docsStage $name) -Force }
    }
    foreach ($relative in @("releases/$Version.md", "acceptance/windows-$Version.json", "acceptance/evidence/$($script:WhinsetVersion)", "assets/brand","assets/cangeq-web.png", "assets/gui-habitation.png", "assets/gui-topology.png", "assets/architecture.png", "acceptance/reconcile-$($script:WhinsetVersion)")) {
        $source = Join-Path $root ('docs/' + $relative)
        if (Test-Path -LiteralPath $source) {
            $destination = Join-Path $docsStage $relative
            New-Item -ItemType Directory -Path (Split-Path $destination -Parent) -Force | Out-Null
            Copy-Item -LiteralPath $source -Destination $destination -Recurse -Force
        }
    }
    $textExtensions = @('.ps1','.psm1','.psd1','.py','.json','.md','.yml','.yaml','.html','.svg','.toml','.txt','.cmd','.bat','.sh','.nu','.xaml','.cs','.cjs')
    foreach ($file in @(Get-ChildItem -LiteralPath $stage -File -Recurse)) {
        $extension = $file.Extension.ToLowerInvariant()
        $isNamedText = $file.Name -in @('LICENSE','.gitignore')
        if ($extension -notin $textExtensions -and -not $isNamedText) { continue }
        $text = [IO.File]::ReadAllText($file.FullName)
        $text = $text.Replace("`r`n", "`n").Replace("`r", "`n")
        if ($extension -in @('.cmd','.bat')) { $text = $text.Replace("`n", "`r`n") }
        # Windows PowerShell 5.1 needs a BOM to decode non-ASCII source reliably.
        $encoding = New-Object Text.UTF8Encoding($extension -in @('.ps1','.psm1','.psd1'))
        [IO.File]::WriteAllText($file.FullName, $text, $encoding)
    }

    $metadata = [ordered]@{
        Product = 'cangeq'
        Version = $script:WhinsetVersion
        Tag = $release.Tag
        ModuleVersion = $release.Core.ToString()
        Channel = $release.Channel
        Prerelease = $release.Prerelease
        Archive = $archiveName
    }
    Write-WhinsetTextFile -Path (Join-Path $stage 'cangeq-release.json') -Text (($metadata | ConvertTo-Json -Compress) + "`n")
    $stagedArchive = Join-Path $stagingRoot $archiveName
    $python = Get-Command python.exe -ErrorAction SilentlyContinue
    if (-not $python) { $python = Get-Command python -ErrorAction SilentlyContinue }
    if (-not $python) { $python = Get-Command python3 -ErrorAction SilentlyContinue }
    if (-not $python) { throw 'Python is required to create the deterministic release archive.' }
    & $python.Source (Join-Path $PSScriptRoot 'Pack-DeterministicZip.py') --source $stage --output $stagedArchive
    if ($LASTEXITCODE -ne 0) { throw "Deterministic ZIP creation failed with exit code $LASTEXITCODE." }
    & $python.Source (Join-Path $root 'tests/Verify-CalVerBundle.py') $stagedArchive $Version
    if ($LASTEXITCODE -ne 0) { throw 'CalVer archive validation failed.' }
    $archivePath = Join-Path $OutputDirectory $archiveName
    Copy-Item -LiteralPath $stagedArchive -Destination $archivePath
    $archiveHash = (Get-FileHash -LiteralPath $archivePath -Algorithm SHA256).Hash.ToLowerInvariant()
    $bootstrapPath = Join-Path $root 'beatwin.txt'
    if ($WriteBootstrap) {
        $bootstrapArgs = @{
            TemplatePath = Join-Path $root 'bootstrap/beatwin.template.txt'
            Version = $Version
            Sha256 = $archiveHash
            OutputPath = $bootstrapPath
            AssetSuffix = $AssetSuffix
        }
        $null = New-WhinsetBootstrapFile @bootstrapArgs
    }
    $integrity = [pscustomobject]@{ Ok=$false; Error='Local bundle: no unpublished remote release URL is used.' }
    if (-not $LocalBundle) { $integrity = Test-WhinsetBootstrapIntegrity -Path $bootstrapPath -ArchivePath $archivePath }
    if (($WriteBootstrap -or $VerifyBootstrap) -and -not $integrity.Ok) { throw "Bootstrap verification failed: $($integrity.Error)" }
    if ($integrity.Ok -and ($integrity.Manifest.Version -cne $Version -or
        $integrity.Manifest.AssetUrl -cne "https://github.com/styayur/cangeq/releases/download/$Version/$archiveName")) {
        throw 'beatwin.txt must pin the exact archive tag and filename.'
    }
    $bootstrapHash = $null
    $bootstrapOutput = $null
    if ($integrity.Ok) {
        $bootstrapOutput = Join-Path $OutputDirectory 'beatwin.txt'
        $text = [IO.File]::ReadAllText($bootstrapPath).Replace("`r`n","`n").Replace("`r","`n")
        Write-WhinsetTextFile -Path $bootstrapOutput -Text $text
        $bootstrapHash = Get-WhinsetHashFile $bootstrapOutput
    }
    $sumsPath = Join-Path $OutputDirectory 'SHA256SUMS.txt'
    $lines = @("$archiveHash  $archiveName")
    if ($bootstrapHash) { $lines += "$bootstrapHash  beatwin.txt" }
    $acceptancePath = $null
    $acceptanceSource = Join-Path $root "docs/acceptance/windows-$Version.json"
    if (Test-Path -LiteralPath $acceptanceSource) {
        $matrix = Read-WhinsetJsonFile -Path $acceptanceSource
        if ($matrix.Release -cne $Version -or $matrix.StableEligible -isnot [bool] -or ($release.Prerelease -and $matrix.StableEligible)) { throw 'Acceptance matrix release policy is invalid.' }
        foreach ($entry in $matrix.Checks) {
            if ($entry.Status -notin @('PASS','FAIL','NOT RUN','BLOCKED','NOT APPLICABLE')) { throw "Invalid acceptance status: $($entry.Id)" }
            if ($entry.Status -eq 'PASS' -and -not $entry.Evidence) { throw "PASS requires evidence: $($entry.Id)" }
        }
        $acceptancePath = Join-Path $OutputDirectory 'acceptance-matrix.json'
        $text = [IO.File]::ReadAllText($acceptanceSource).Replace("`r`n","`n").Replace("`r","`n")
        Write-WhinsetTextFile -Path $acceptancePath -Text $text
        $lines += "$(Get-WhinsetHashFile $acceptancePath)  acceptance-matrix.json"
    }
    Write-WhinsetTextFile -Path $sumsPath -Text (($lines -join "`n") + "`n")
    return [pscustomobject][ordered]@{ Version=$Version; ArchivePath=$archivePath; ArchiveSha256=$archiveHash; BootstrapPath=$bootstrapOutput; BootstrapSha256=$bootstrapHash; SumsPath=$sumsPath; AcceptancePath=$acceptancePath; BootstrapIntegrity=$integrity }
} finally {
    if (Test-Path -LiteralPath $stagingRoot) {
        $resolvedStage = [IO.Path]::GetFullPath($stagingRoot)
        $systemTemp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd([IO.Path]::DirectorySeparatorChar,[IO.Path]::AltDirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
        if ($resolvedStage.StartsWith($systemTemp, [StringComparison]::OrdinalIgnoreCase) -and (Split-Path $resolvedStage -Leaf) -like 'cangeq-stage-*') { Remove-Item -LiteralPath $resolvedStage -Recurse -Force -ErrorAction SilentlyContinue }
    }
}
