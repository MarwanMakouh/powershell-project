@{
    # Script module that is loaded when the module is imported.
    RootModule           = 'PSBar.psm1'

    # Version of this module (Semantic Versioning: MAJOR.MINOR.PATCH).
    ModuleVersion        = '1.4.0'

    # Unique identity of this module. Never change it.
    GUID                 = '8f300337-d496-4c0f-a8dc-71d8f0d639ad'

    Author               = 'Marwan Makouh'
    Copyright            = '(c) 2026 Marwan Makouh. All rights reserved.'
    Description          = 'Central management of distributed bar locations: deployment via remoting, authorization via AD groups, synchronization of local SQLite databases to a central host, scheduled tasks and status checks.'

    # The code runs on the servers in Windows PowerShell 5.1 via remoting.
    PowerShellVersion    = '5.1'
    CompatiblePSEditions = @('Desktop', 'Core')

    # Deliberately empty: dependencies (such as PSSQLite) are checked when
    # they are needed, so the module still loads when one is missing.
    RequiredModules      = @()

    # Explicit list, no wildcard. Every new public function must be added here.
    FunctionsToExport    = @(
        'Add-PSBarDelivery',
        'Complete-PSBarSync',
        'Export-PSBarOrderProposal',
        'Export-PSBarPendingData',
        'Get-PSBarActivity',
        'Get-PSBarActivityType',
        'Get-PSBarCatalog',
        'Get-PSBarConfig',
        'Get-PSBarConsumption',
        'Get-PSBarForecast',
        'Get-PSBarHostStatus',
        'Get-PSBarOrderProposal',
        'Get-PSBarProduct',
        'Get-PSBarStock',
        'Get-PSBarStockCount',
        'Get-PSBarSupplier',
        'Get-PSBarSyncLog',
        'Import-PSBarActivity',
        'Import-PSBarCatalog',
        'Initialize-PSBarCentral',
        'Initialize-PSBarDatabase',
        'Install-PSBar',
        'Invoke-PSBarMaintenance',
        'Invoke-PSBarScheduledRun',
        'New-PSBarActivity',
        'New-PSBarActivityType',
        'New-PSBarProduct',
        'New-PSBarStockCount',
        'New-PSBarSupplier',
        'Register-PSBarTask',
        'Remove-PSBarActivity',
        'Remove-PSBarProduct',
        'Repair-PSBarEndpoint',
        'Restore-PSBarDatabase',
        'Save-PSBarCredential',
        'Send-PSBarOrderProposal',
        'Set-PSBarConfig',
        'Set-PSBarProduct',
        'Show-PSBarDashboard',
        'Sync-PSBarData',
        'Test-PSBarConfiguration',
        'Test-PSBarEndpoint',
        'Unregister-PSBarTask',
        'Update-PSBarActivityFactor'
    )
    CmdletsToExport      = @()

    # Default views (for example the table of Get-PSBarSyncLog).
    FormatsToProcess     = @('PSBar.Format.ps1xml')
    VariablesToExport    = @()
    AliasesToExport      = @()

    PrivateData          = @{
        PSData = @{
            Tags         = @('PSBar', 'Inventory', 'Remoting', 'SQLite', 'ActiveDirectory', 'Automation')
            ProjectUri   = 'https://github.com/MarwanMakouh/powershell-project'
            ReleaseNotes = 'See CHANGELOG.md in the repository.'
        }
    }
}
