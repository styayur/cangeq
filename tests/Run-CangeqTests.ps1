#requires -Version 5.1
# Exercise the real CLI router and setup coordinator. No installer, network or UAC.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$root = Split-Path $PSScriptRoot -Parent
$fixture = Join-Path ([IO.Path]::GetTempPath()) ('cangeq-compat-' + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $fixture
$before = @{}
function Assert-Result($Condition, [string]$Message) {
    if (!$Condition) { throw $Message }
    Write-Output "PASS $Message"
}
try {
    foreach ($prefix in 'CANGEQ','WHINSET') {
        foreach ($key in 'STORAGE_CONFIG','SESSION_LOG_ROOT','DATA_ROOT','STATE_ROOT','INSTALL_ROOT','LEGACY_STATE_ROOT','SKIP_PATH_UPDATE') {
            $name = $prefix + '_' + $key
            $before[$name] = [Environment]::GetEnvironmentVariable($name)
            [Environment]::SetEnvironmentVariable($name,$null)
        }
    }
    $env:WHINSET_SESSION_LOG_ROOT = Join-Path $fixture 'sessions'
    $env:WHINSET_STORAGE_CONFIG = Join-Path $fixture 'settings.json'
    $env:CANGEQ_STORAGE_CONFIG = Join-Path $fixture 'other.json'
    foreach ($entry in 'cangeq.ps1','whinset.ps1') {
        $path = Join-Path $root $entry
        $conflict = & $path version -Json | ConvertFrom-Json
        Assert-Result ($LASTEXITCODE -eq 2 -and $conflict.Error -like '*CANGEQ_STORAGE_CONFIG*WHINSET_STORAGE_CONFIG*' -and !$conflict.Error.Contains($fixture)) "$entry reports both sources without values"
        $events = Join-Path $fixture 'events.jsonl'
        $helpInfo = & $path source-preflight -Help -EventsPath $events -Json | ConvertFrom-Json
        Assert-Result ($helpInfo.Text -like '*source-preflight*' -and !(Test-Path $events)) "$entry observer help bypasses event sinks"
        $result = & $path source-preflight -Project $fixture -TargetVersion HEAD -Json | ConvertFrom-Json
        Assert-Result ($LASTEXITCODE -eq 0 -and $result.Command -eq 'source-preflight' -and $result.Status -eq 'Undetermined') "$entry observes without resolving installation settings"
    }
    Assert-Result (@(Get-ChildItem -Force $fixture).Count -eq 0) 'Observer and conflict paths created no session or settings'
    $env:CANGEQ_STORAGE_CONFIG = $null
    Copy-Item -LiteralPath (Join-Path $root 'config/genesis.json') -Destination $env:WHINSET_STORAGE_CONFIG
    $initial = (Get-FileHash $env:WHINSET_STORAGE_CONFIG).Hash
    $legacy = & (Join-Path $root 'whinset.ps1') version -Json | ConvertFrom-Json
    $current = & (Join-Path $root 'cangeq.ps1') version -Json | ConvertFrom-Json
    Assert-Result ($legacy.Version -ceq $current.Version -and $current.ProductName -ceq 'cangeq' -and $current.Name -ceq 'Whinset') 'Legacy version field and new product name'
    $module = Import-Module (Join-Path $root 'src/Whinset.psd1') -Force -PassThru
    Assert-Result ((Get-Alias cangeq).Definition -ceq (Get-Alias whinset).Definition) 'Both aliases resolve to one engine'
    Assert-Result ($module.PrivateData.PSData.ProjectUri -ceq 'https://github.com/styayur/cangeq') 'Module points to the renamed repository'
    $old = & $module { Resolve-WhinsetDesktopSettings }
    $env:CANGEQ_STORAGE_CONFIG = $env:WHINSET_STORAGE_CONFIG
    $both = & $module { Resolve-WhinsetDesktopSettings }
    $env:WHINSET_STORAGE_CONFIG = $null
    $new = & $module { Resolve-WhinsetDesktopSettings }
    $sample = $old | ConvertTo-Json -Depth 40
    Assert-Result (($new | ConvertTo-Json -Depth 40) -ceq $sample -and ($both | ConvertTo-Json -Depth 40) -ceq $sample -and (Get-FileHash $env:CANGEQ_STORAGE_CONFIG).Hash -ceq $initial) 'Both configuration prefixes read identical settings without migration'
    $env:CANGEQ_STORAGE_CONFIG = $null
    $prior = Join-Path $fixture 'old-plan.json'
    [IO.File]::WriteAllText($prior,'{"Identity":{},"Request":{},"WhinsetVersion":"3.1.0-beta.1"}')
    $blocked = $false
    try { & $module { param($Path) Get-WhinsetTrustedPlan -PlanPath $Path -ExpectedPlanHash ('0'*64) } $prior }
    catch { $blocked = $_.Exception.Message -like '*different Whinset version*' }
    Assert-Result $blocked 'Previous version cannot authorize a replay'
    & $module {
        param($Directory)
        $script:starts = 0
        $script:prepared = 0
        function Initialize-WhinsetPackageManager {
            $script:prepared++
            return [pscustomobject]@{ Ready=$true; Changed=$false }
        }
        function New-WhinsetPlan {
            param([switch]$AcceptAgreements)
            [pscustomobject]@{ Identity=[ordered]@{ Decision='fixture' }; PlanHash='fixture'; Summary='fixture'
                Warnings=@(); Blockers=@(); Operations=@(); Accepted=[bool]$AcceptAgreements }
        }
        function Invoke-WhinsetApplyPlan {
            param($Plan,[switch]$AcceptAgreements)
            if (!$AcceptAgreements -or !$Plan.Accepted) { throw 'Setup failed to pass agreement acceptance' }
            $script:starts++
            [pscustomobject]@{ ExitCode=0; Plan=$null; State=$null; Paths=$null; Report=$null }
        }
        $params = @{ DataRoot=$Directory; StateDirectory=$Directory; Package='Git'; Json=$true }
        $preview = cangeq apply -PlanOnly @params | ConvertFrom-Json
        if ($preview.Accepted -or $script:starts -or $script:prepared -or $LASTEXITCODE) { throw 'Preview reached execution' }
        $ordinary = whinset apply @params | ConvertFrom-Json
        if (!$ordinary.Ok -or $script:starts -ne 1 -or $script:prepared -ne 1) { throw "Ordinary apply failed $($ordinary.Error)" }
        $missing = cangeq apply -ExpectedReviewHash $preview.ReviewHash @params | ConvertFrom-Json
        if ($missing.ExitCode -ne 2 -or $script:starts -ne 1) { throw 'Reviewed apply needs explicit acceptance' }
        $changed = cangeq apply -ExpectedReviewHash ('0'*64) -AcceptAgreements @params | ConvertFrom-Json
        if ($changed.ExitCode -ne 2 -or $changed.Error -notlike 'ReviewChanged:*' -or $script:starts -ne 1) { throw 'Changed review accepted' }
        $reviewed = cangeq apply -ExpectedReviewHash $preview.ReviewHash -AcceptAgreements @params | ConvertFrom-Json
        if (!$reviewed.Ok -or $script:starts -ne 2 -or $script:prepared -ne 1) { throw 'Reviewed invocation failed or bootstrapped' }
    } $fixture
    Write-Output 'PASS Preview, ordinary apply, missing acceptance, changed and matching review'
    $view = Get-Content (Join-Path $root 'ui/Whinset.Gui.ps1') -Raw
    Assert-Result ($view.Contains("'-ExpectedReviewHash',"+'$digest'+",'-AcceptAgreements'") -and $view.Contains('Whinset.Gui.SingleInstance')) 'GUI keeps reviewed consent and shared instance lock'
    $apply = Get-Content (Join-Path $root 'src/Whinset/07-Apply.ps1') -Raw
    Assert-Result ($apply.Contains("'Local\Whinset-v2'")) 'Both brands preserve the existing apply mutex'
} finally {
    foreach ($name in $before.Keys) { [Environment]::SetEnvironmentVariable($name,$before[$name]) }
    $parent = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
    $target = [IO.Path]::GetFullPath($fixture)
    if ([IO.Path]::GetDirectoryName($target) -eq $parent -and [IO.Path]::GetFileName($target) -match '^cangeq-compat-[0-9a-f]{32}$') {
        Remove-Item -LiteralPath $target -Force -Recurse
    }
}
exit 0
