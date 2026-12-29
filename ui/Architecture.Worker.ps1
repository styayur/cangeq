#requires -Version 5.1
param($Request)
$ErrorActionPreference='Stop'
if ($env:CANGEQ_PREVIEW_ONLY -eq '1') { throw 'Offline profile preview only.' }
$repo=Split-Path $PSScriptRoot -Parent
. (Join-Path $repo 'scripts/Architecture.ps1')
if ($Request.Job -eq 'Capture') { return Get-CangeqInventory }
if ($Request.Job -eq 'Volumes') {
    $engine=Import-Module (Join-Path $repo 'src/Whinset.psd1') -PassThru
    return & $engine { Get-WhinsetWorkspaceDrives | Where-Object { !$_.Removable -and $_.FileSystem -eq 'NTFS' } }
}
Test-CangeqProfile $Request.Profile
if ($Request.Profile.PSObject.Properties['Configure'] -and
    ($Request.Configure -ne $Request.Profile.Configure -or $Request.Strict -ne $Request.Profile.StrictLocation)) { throw 'Runtime or location choices changed. Review again.' }
if ($Request.Selected | Where-Object { $_ -notin ($Request.Profile.Now+$Request.Profile.Development+$Request.Profile.Later) }) { throw 'Review the updated package selection.' }
if ($Request.Job -eq 'Apply' -and ($env:CANGEQ_ACCESS_BINDINGS -or !$Request.Confirmed -or $Request.Hash -cnotmatch '\A[0-9a-f]{64}\z')) {
    throw 'Missing new-machine consent or review hash.'
}
$engine=Import-Module (Join-Path $repo 'src/Whinset.psd1') -PassThru
$reviewResult=& $engine {
    param($r)
    $script:ArchitectureProgress=$r['Progress']
    $layout=New-CangeqLayout $r.Profile $r.Volume $r.Pins $r.Selected -Configure:$r.Configure
    if ($r.Job -eq 'Folders') { return Get-CangeqDirectoryReview $layout $r['Hash'] }
    if ($r.Job -notin 'Software','Apply') { throw 'Unexpected job.' }
    $directoryCheck=Get-CangeqDirectoryReview $layout
    if ($directoryCheck.Blocked -or @($directoryCheck.Items|Where-Object Status -ne Exists).Count) { throw 'Resolve directory conflicts and create missing folders first.' }
    if ($r.Job -eq 'Apply' -and $directoryCheck.Hash -cne $r.DirectoryHash) { throw 'Drive, folders or settings changed. Review again.' }
    $review=Get-CangeqInstallationReview $layout -StrictLocation:$r.Strict
    $review | Add-Member NoteProperty Variables $layout.Environment
    $review | Add-Member NoteProperty DirectoryHash $directoryCheck.Hash
    $review
} $Request
if ($Request.Job -ne 'Apply') { return $reviewResult }
if ($reviewResult.Hash -cne $Request.Hash -or $reviewResult.Blockers.Count -or
    @($reviewResult.Items | Where-Object { $_.Paused -or $_.Mode -eq 'Conflict' }).Count) { throw 'Software review changed or blocked.' }
$params=$reviewResult.Args
$response=Invoke-Whinset apply @params -AcceptAgreements -ExpectedReviewHash $Request.Hash -Json
$parsed=ConvertFrom-StewardJson ($response -join [Environment]::NewLine)
if (!$parsed) { throw 'No installation receipt. Review state before retrying.' }
$parsed
