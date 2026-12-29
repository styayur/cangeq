@{
    RootModule = 'Whinset.psm1'
    ModuleVersion = '2026.12.0'
    GUID = '64b695de-31d1-4a74-9a31-56b0e4ceb97a'
    Author = 'styayur'
    CompanyName = 'cangeq'
    Copyright = '(c) 2026 styayur. MIT License.'
    Description = 'cangeq - Windows Workstation Lifecycle Management'
    PowerShellVersion = '5.1'
    CompatiblePSEditions = @('Desktop','Core')
    FunctionsToExport = @('Invoke-Whinset')
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @('whinset','cangeq')
    PrivateData = @{
        PSData = @{
            Tags = @('Windows','Provisioning','WinGet','PowerShell','UAC')
            LicenseUri = 'https://github.com/styayur/cangeq/blob/main/LICENSE'
            ProjectUri = 'https://github.com/styayur/cangeq'
            ReleaseNotes = 'https://github.com/styayur/cangeq/releases'
        }
    }
}
