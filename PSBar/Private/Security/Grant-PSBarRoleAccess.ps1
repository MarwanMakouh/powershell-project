function Grant-PSBarRoleAccess {
    <#
    .SYNOPSIS
        Gives the AD groups of the PSBar roles Modify on the PSBar folders of this computer.

    .DESCRIPTION
        A bar employee enters counts and deliveries in the local database,
        under his own account: through the dashboard or New-PSBarStockCount.
        SQLite writes the database file and, next to it, a journal file, so
        the account needs Modify on the data folder; the log file needs the
        same on the log folder. By default only SYSTEM, Administrators and
        the service account can change those folders, so a member of
        PSBar-Tellers got "attempt to write a readonly database".

        This gives every group of Roles in the configuration (Teller, Manager
        and Admin: Get-PSBarRoleGroup -Role Teller, the groups that grant at
        least the Teller role) Modify on every folder in -Path, inherited by
        its subfolders and files (Set-PSBarFolderPermission). A group does
        not become an administrator, and which commands its members may run
        is still decided by Assert-PSBarPermission.

        A group that cannot be found (for example a typing error in Roles)
        gives a warning and is skipped; the other groups still get their
        rights. Idempotent: rights that are there already are left alone.
        Follows -WhatIf of the caller.

        Returns one object per group and folder with Target, Account, Change
        ('Added' or 'Unchanged') and Detail.

    .PARAMETER Path
        The folders, for example the DataPath and LogPath of the configuration.

    .EXAMPLE
        Grant-PSBarRoleAccess -Path 'C:\ProgramData\PSBar\data', 'C:\ProgramData\PSBar\logs'

        What Install-PSBar does on a bar location.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Only a wrapper: Set-PSBarFolderPermission makes the change and calls ShouldProcess itself; -WhatIf of the caller reaches it through $WhatIfPreference.')]
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string[]]$Path
    )

    $groups = @(Get-PSBarRoleGroup -Role Teller -ErrorAction Stop | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Sort-Object -Unique)
    foreach ($group in $groups) {
        foreach ($folder in $Path) {
            try {
                Set-PSBarFolderPermission -Path $folder -Account $group -ErrorAction Stop
            }
            catch {
                Write-Warning "The role group $group did not get Modify on ${folder}: $($_.Exception.Message)"
            }
        }
    }
}
