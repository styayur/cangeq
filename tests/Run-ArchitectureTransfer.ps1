#requires -Version 5.1
[CmdletBinding()]
param([ValidateSet('Export','Import')][string]$Mode,[string]$Transfer)
$ErrorActionPreference='Stop'
if ($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted') { throw 'Only for disposable hosted Windows runners.' }
$repo=Split-Path $PSScriptRoot -Parent
$profileFile=Join-Path $Transfer 'example.json'
$clock=[Diagnostics.Stopwatch]::StartNew()
. "$repo\ui\Architecture.ps1" -NoShow -Restore -ProfilePath $profileFile
$script:presses=0
function Invoke-TestClick($control) {
    $win.UpdateLayout()
    [void]$win.Dispatcher.Invoke([Windows.Threading.DispatcherPriority]::Background,[action]{})
    if (!$control.IsEnabled -or !$control.IsVisible) { throw "Unavailable $($control.Name) $($c.Status.Text)" }
    $script:presses++
    $control.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
    $wait=[Diagnostics.Stopwatch]::StartNew()
    do {
        [void]$win.Dispatcher.Invoke([Windows.Threading.DispatcherPriority]::Background,[action]{})
        if ($wait.Elapsed.TotalSeconds -gt 240) { throw 'WPF step timed out.' }
        Start-Sleep -Milliseconds 60
    } while ($state.Busy)
    if ($state.Error) { throw "$($c.Status.Text) $($state.Error)" }
    $win.UpdateLayout()
    Write-Output "WPF $($control.Name) -> $($state.View)"
}
try {
    $win.Show()
    if ($Mode -eq 'Export') {
        # The data source is synthetic. Use the real serializer and WPF controls.
        $synthetic=[pscustomobject]@{Software=@([pscustomobject]@{Key='Notepad3';Version='1.0';Decision='Recommend'})}
        $profile=New-CangeqProfile $synthetic
        $profile.Roots=@($profile.Roots|ForEach-Object {$_.Replace('=','=test-'+$env:GITHUB_RUN_ID+'-')})
        Set-ArchitectureProfile $profile
        Update-ArchitectureTree Notepad3
        $c.Relative.Text='Editors\Notepad3'
        Invoke-TestClick $c.Change
        Write-StewardJson $profileFile (New-CangeqEnvelope $state.Profile)
        $c.Configure.IsChecked=$true
        $c.NodeVersion.Text='24'
        $c.PnpmVersion.Text='12.31.0'
        Write-StewardJson (Join-Path $Transfer 'preferences.json') (Get-ArchitectureExport)
        Write-Output 'Synthetic selection exported without old device bindings.'
    } else {
        $version=Get-CimInstance Win32_OperatingSystem -Property Caption,ProductType
        Write-Output "Runner OS $($version.Caption) · $($PSVersionTable.PSVersion)"
        $c.FilePath.Text=Join-Path $Transfer 'preferences.json'
        Invoke-TestClick $c.Restore
        if (!$c.Configure.IsChecked -or $c.PnpmVersion.Text -ne '12.31.0' -or $state.Hash -or $c.Volume.SelectedItem) {throw 'Preference transfer failed.'}
        Show-ArchitecturePage 0
        $c.FilePath.Text=$profileFile
        Write-Output "New-format WPF import events=$script:presses"
        $script:presses=0
        Invoke-TestClick $c.Restore
        if ($c.Configure.IsChecked) {throw 'Old profile inherited runtime setup.'}
        if ($state.View -ne 'Edit' -or $c.Volume.SelectedItem -or $state.Profile.Now.Count -ne 1) { throw 'Unexpected imported state.' }
        Invoke-TestClick $c.Refresh
        if (!$state.Volumes.Count) { throw "No fixed data volume on this runner. $($c.Status.Text)" }
        $c.Volume.SelectedIndex=0
        $folders=@($state.Profile.Folders)
        Invoke-TestClick $c.Preview
        if (!$state.Hash) { throw "Missing directory review $($c.Status.Text) $($c.Log.Text)" }
        Invoke-TestClick $c.Create
        if ($state.View -ne 'Created' -or $c.Log.Text -notmatch 'Created') { throw "Directory creation failed $($c.Log.Text)" }
        $first=$script:presses
        Invoke-TestClick $c.Back
        Invoke-TestClick $c.Preview
        if ($c.Log.Text -match '(?m)^Create ' -or $c.Log.Text -notmatch 'Exists') { throw 'Repeated plan differs.' }
        Invoke-TestClick $c.Review
        if ($state.View -ne 'Software') { throw "No software review. $($c.Status.Text)" }
        if ($version.ProductType -ne 1) {
            if ($state.Install -or $c.Apply.IsVisible -or $c.Log.Text -notmatch 'Windows 11') { throw 'Server must not authorize client deployment.' }
            Write-Output 'GUI deployment BLOCKED by Windows client gate. No simulated client identity.'
        }
        Write-Output "ElapsedMs=$($clock.ElapsedMilliseconds) WpfButtonEventsThroughFolders=$first TotalEvents=$script:presses Folders=$($folders.Count) InteractiveUAC=NOT_RUN"
        # Change a harmless fixture after review. A stale confirmation must fail
        # before any of the remaining directories can be created.
        Invoke-TestClick $c.Back
        Update-ArchitectureTree Work
        $c.Relative.Text="changed-$env:GITHUB_RUN_ID"
        Invoke-TestClick $c.Change
        Invoke-TestClick $c.Preview
        $newWork=(Get-RootMap).Work
        [void][IO.Directory]::CreateDirectory($newWork)
        $rejected=$false
        try { Invoke-TestClick $c.Create }
        catch { if ($c.Status.Text -match 'Layout, free space or identity changed') { $rejected=$true } else { throw } }
        if (!$rejected -or [IO.Directory]::Exists("$newWork\projects")) { throw 'Stale authorization was accepted.' }
        Invoke-TestClick $c.Back
        Invoke-TestClick $c.Preview
        Invoke-TestClick $c.Create
        if (![IO.Directory]::Exists("$newWork\projects")) { throw 'Recovery did not create the missing folder.' }
        Write-Output 'PASS independent folder change, stale review refusal and GUI retry'
    }
} finally { $win.Close() }
$global:LASTEXITCODE=0
