#requires -Version 5.1
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'src/Whinset/00-Constants.ps1')
. (Join-Path $root 'src/Whinset/01-Utilities.ps1')
. (Join-Path $root 'scripts/Bootstrap.ps1')
$count = 0

function Assert-CalVer([bool]$Valid, [string]$Label) {
    if (-not $Valid) { throw "Failed: $Label" }
    $script:count++
}
function Assert-Rejected([scriptblock]$Action, [string]$Label, [string]$Reason = '*') {
    $failed = $false
    try { $null = & $Action } catch { if ($_.Exception.Message -notlike $Reason) { throw }; $failed = $true }
    Assert-CalVer $failed "expected rejection of $Label"
}

foreach ($bad in @(
    'v2026.0.0','v2026.13.0','v2026.01.0','v2026.1.00','v2026.1.02',
    'v2026.12.0-beta.0','v2026.12.0-beta.01','v2026.12.0-rc','v2026.12.0-RC.1',
    'v2026.12.0-alpha.1','v2026.12.0+info','v2026.12.0-beta.1.1','2026.12.0',
    'V2026.12.0','v026.12.0','v0000.12.0','v2.6.0','v3.1.0-beta.1',("v2026.12.0" + [char]10)
)) {
    Assert-Rejected { ConvertFrom-CangeqTag $bad } $bad
}
$sequence = @('v2.6.0','v3.1.0-beta.1','v2026.9.10','v2026.10.0','v2026.12.0-beta.1','v2026.12.0-beta.2','v2026.12.0-beta.10',
    'v2026.12.0-rc.1','v2026.12.0','v2026.12.1','v2026.12.10','v2027.1.0')
for ($i = 1; $i -lt $sequence.Count; $i++) {
    Assert-CalVer ((Compare-CangeqTag $sequence[$i] $sequence[$i-1]) -gt 0) "numeric ordering of $($sequence[$i])"
}
Assert-CalVer ((Compare-CangeqTag 'v2026.12.1' 'v2026.12.1') -eq 0) 'equal tags'
Assert-CalVer ((ConvertFrom-CangeqTag v2.6.0 -AllowLegacy).Legacy) 'legacy classification'
Assert-CalVer ((ConvertFrom-CangeqTag v2026.12.0-beta.1).Prerelease) 'beta flagged'
Assert-CalVer (-not (ConvertFrom-CangeqTag v2026.12.0).Prerelease) 'stable flagged'
$december = [datetimeoffset]'2027-01-01T00:30:00+01:00'
$january = [datetimeoffset]'2027-01-01T00:30:00Z'
Assert-CangeqPublication 'v2026.12.0-beta.1' @('v2.6.0','v3.1.0-beta.1') $december
Assert-CangeqPublication 'v2026.12.0-beta.2' @('v2026.12.0-beta.1') $december
Assert-CangeqPublication 'v2026.12.0-rc.1' @('v2026.12.0-beta.2') $december
Assert-CangeqPublication 'v2026.12.0' @('v2026.12.0-rc.1') $december
Assert-CangeqPublication 'v2026.12.1' @('v2026.12.0') $december
Assert-CangeqPublication 'v2027.1.0' @('v2026.12.1') $january
Assert-Rejected { Assert-CangeqPublication 'v2026.12.0' @('v2026.12.0') $december } 'duplicate stable'
Assert-Rejected { Assert-CangeqPublication 'v2026.12.0-beta.1' @('v2026.12.0-beta.1') $december } 'duplicate beta'
Assert-Rejected { Assert-CangeqPublication 'v2026.12.0-beta.3' @('v2026.12.0-beta.1') $december } 'skipped beta'
Assert-Rejected { Assert-CangeqPublication 'v2026.12.0-beta.2' @('v2026.12.0-rc.1') $december } 'channel reversal'
Assert-Rejected { Assert-CangeqPublication 'v2026.12.1' @() $december } 'first monthly release numbered 1'
Assert-Rejected { Assert-CangeqPublication 'v2026.12.2' @('v2026.12.0') $december } 'skipped micro'
Assert-Rejected { Assert-CangeqPublication 'v2026.12.0-beta.1' @() $january } 'stale candidate'
Assert-Rejected { Assert-CangeqPublication 'v2027.1.0' @() $december } 'future month'
Assert-Rejected { Get-CangeqArchiveName 'v2026.12.0' '../archive' } 'unsafe asset suffix'
Assert-Rejected { Get-CangeqArchiveName 'v2026.12.0' '-beta.1-windows' } 'asset suffix imitating a prerelease'
Assert-CalVer ((Get-CangeqArchiveName 'v3.1.0-beta.1' '-windows') -ceq 'Whinset-v3.1.0-beta.1-windows.zip') 'legacy filename'
Assert-CalVer ((Get-CangeqArchiveName 'v2026.12.0-rc.1') -ceq 'cangeq-v2026.12.0-rc.1.zip') 'RC filename'
$tag = 'v' + $script:WhinsetVersion
Assert-CangeqSourceVersion -Root $root -Tag $tag
Assert-Rejected { Assert-CangeqSourceVersion -Root $root -Tag "$tag-extra" } 'mismatched product tag'
$matrix = Read-WhinsetJsonFile (Join-Path $root "docs/acceptance/windows-$tag.json")
Assert-CalVer ($matrix.Release -ceq $tag -and (-not (ConvertFrom-CangeqTag $tag).Prerelease -or $matrix.StableEligible -eq $false)) 'matrix release and channel'
$workflow = [IO.File]::ReadAllText((Join-Path $root '.github/workflows/release.yml'))
Assert-CalVer ($workflow.Contains('flags+=(--prerelease --latest=false)') -and $workflow.Contains('Assert-CangeqPublication')) 'prereleases preserve Latest'
Assert-CalVer ($workflow.Contains('grep -Fxq -- "$VERSION"') -and $workflow.Contains('gh release create') -and
    $workflow -notmatch '(?:--clobber|gh release (?:edit|delete|upload))') 'reject occupied draft or release without overwriting'
$build = Join-Path $root 'scripts/Build-Release.ps1'
$occupied = Join-Path ([IO.Path]::GetTempPath()) ('cangeq-occupied-' + [guid]::NewGuid().ToString('N'))
$marker = Join-Path $occupied 'SHA256SUMS.txt'
try {
    [void][IO.Directory]::CreateDirectory($occupied)
    [IO.File]::WriteAllText($marker,'preserve')
    Assert-Rejected { & $build -Version $tag -LocalBundle -OutputDirectory $occupied } 'occupied release directory' 'Use an empty release directory*'
    Assert-CalVer ([IO.File]::ReadAllText($marker) -ceq 'preserve') 'previous evidence preserved'
    Assert-Rejected { & $build -Version $tag -LocalBundle -OutputDirectory $root } 'output within the source tree' 'Use an output directory outside*'
} finally {
    if (Test-Path -LiteralPath $marker) { Remove-Item -LiteralPath $marker }
    if (Test-Path -LiteralPath $occupied) { [IO.Directory]::Delete($occupied) }
}
$pin = Join-Path ([IO.Path]::GetTempPath()) ('cangeq-pin-' + [guid]::NewGuid().ToString('N') + '.txt')
try {
    $manifest = New-WhinsetBootstrapFile -TemplatePath (Join-Path $root 'bootstrap/beatwin.template.txt') -Version 'v2026.12.0-beta.1' -Sha256 ('a' * 64) -OutputPath $pin -AssetSuffix '-windows'
    Assert-CalVer ($manifest.AssetUrl -ceq 'https://github.com/styayur/cangeq/releases/download/v2026.12.0-beta.1/cangeq-v2026.12.0-beta.1-windows.zip') 'full bootstrap filename'
    Assert-CalVer ($manifest.Text.Contains("'cangeq.ps1'") -and $manifest.Text.Contains('$WhinsetMode = ''plan''')) 'preferred CLI and plan default'
    Write-WhinsetTextFile $pin ($manifest.Text.Replace('styayur/cangeq/', 'styayur/whinset/'))
    Assert-Rejected { Get-WhinsetBootstrapManifest $pin } 'legacy repository for a new release'
    foreach ($bad in @('Whinset-v2026.12.0-beta.1-windows.zip','cangeq-v2026.12.0-beta.2-windows.zip','cangeq-v2026.12.0-beta.1-windows.zip?x=1')) {
        $url = $manifest.AssetUrl.Replace('cangeq-v2026.12.0-beta.1-windows.zip',$bad)
        Write-WhinsetTextFile $pin ($manifest.Text.Replace($manifest.AssetUrl,$url))
        Assert-Rejected { Get-WhinsetBootstrapManifest $pin } "incorrect bootstrap asset $bad"
    }
} finally {
    if (Test-Path -LiteralPath $pin) { Remove-Item -LiteralPath $pin -Force }
}
$architecture='v2026.12.0-beta.3'
$matrix=Get-Content -LiteralPath "$root/docs/acceptance/windows-$architecture.json" -Raw -Encoding UTF8 | ConvertFrom-Json
$decision=$matrix.ReleaseDecision
Assert-CalVer ($decision.Version -ceq $architecture -and (ConvertFrom-CangeqTag $architecture).Prerelease -and $decision.Prerelease -and !$decision.Draft -and !$decision.Latest -and !$matrix.StableEligible -and $decision.StableLatest -ceq 'v2.6.0') 'Architecture prerelease authorization only'
$a2=@($matrix.Checks|Where-Object Id -eq A2)
Assert-CalVer ($a2.Count -eq 1 -and $a2[0].Status -ceq 'BLOCKED' -and $a2[0].Evidence -and (Test-Path -LiteralPath "$root/$($a2[0].Evidence)")) 'A2 remains blocked with evidence'
Assert-CalVer (@($matrix.Checks|Where-Object { $_.Id -match '^W[1-8]$' -and $_.Status -ceq 'NOT RUN' }).Count -eq 8) 'open client checks'
$workflow=[IO.File]::ReadAllText("$root/.github/workflows/release.yml")
Assert-CalVer ($workflow.Contains('--prerelease --latest=false') -and $workflow.Contains('if (-not $release.Prerelease)') -and $workflow.Contains('-not $matrix.StableEligible') -and $workflow.Contains('Verify published payload and exact producer identity')) 'release channel, stable and provenance gates'
Write-Output "CalVer: $count assertions and six publication sequences passed."
exit 0
