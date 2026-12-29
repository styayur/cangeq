#requires -Version 5.1
param($Request)
$ErrorActionPreference='Stop'
$repo=Split-Path $PSScriptRoot -Parent
. (Join-Path $repo 'scripts/Architecture.ps1')
if ($Request.Job -eq 'Capture') { return Get-CangeqInventory }
if ($Request.Job -eq 'Volumes') {
    $engine=Import-Module (Join-Path $repo 'src/Whinset.psd1') -PassThru
    return & $engine { Get-WhinsetWorkspaceDrives | Where-Object { !$_.Removable -and $_.FileSystem -eq 'NTFS' } }
}
if ($Request.Job -eq 'Apply') {
    if ($env:CANGEQ_ACCESS_BINDINGS -or !$Request.Confirmed -or $Request.Hash -cnotmatch '^[0-9a-f]{64}$') { throw 'Missing new-machine consent or review hash.' }
    $engine=Import-Module (Join-Path $repo 'src/Whinset.psd1') -PassThru
    $params=$Request.Args
    $response=Invoke-Whinset apply @params -AcceptAgreements -ExpectedReviewHash $Request.Hash -Json
    $parsed=ConvertFrom-StewardJson ($response -join [Environment]::NewLine)
    if (!$parsed) { throw 'No installation receipt. Review state before retrying.' }
    return $parsed
}
Test-CangeqProfile $Request.Profile
if ($Request.Selected | Where-Object { $_ -notin ($Request.Profile.Now+$Request.Profile.Development+$Request.Profile.Later) }) { throw 'Review the updated package selection.' }
$engine=Import-Module (Join-Path $repo 'src/Whinset.psd1') -PassThru
& $engine {
    param($r)
    $layout=New-CangeqLayout $r.Profile $r.Volume $r.Pins $r.Selected -Configure:$r.Configure
    if ($r.Job -eq 'Folders') { return Get-CangeqDirectoryReview $layout $r['Hash'] }
    if ($r.Job -ne 'Software') { throw 'Unexpected job.' }
    $directoryCheck=Get-CangeqDirectoryReview $layout
    if ($directoryCheck.Blocked) { throw 'Directory conflict. Resolve it before deployment.' }
    $review=Get-CangeqInstallationReview $layout -StrictLocation:$r.Strict
    $review | Add-Member NoteProperty Variables $layout.Environment
    $review
} $Request
