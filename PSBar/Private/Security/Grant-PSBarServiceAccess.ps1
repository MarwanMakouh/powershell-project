function Grant-PSBarServiceAccess {
    <#
    .SYNOPSIS
        Gives the PSBar service account the rights it needs on this computer.

    .DESCRIPTION
        Runs on the computer itself, as administrator: on a bar location
        (called by Install-PSBar, through remoting) and on the central host
        (called by Initialize-PSBarCentral). It gives the account:

          - Modify rights on every folder in -Path (Set-PSBarFolderPermission)
          - with -RemoteManagement: membership of the local group Remote
            Management Users (Add-PSBarRemoteManagementMember), so it may
            connect with PowerShell Remoting without being an administrator

        Nothing more: the account does not become an administrator. Which
        PSBar actions it may run is decided by its AD groups (the roles).

        Every step is idempotent, so running it again changes nothing. Under
        -WhatIf of the caller (for example Initialize-PSBarCentral -WhatIf)
        nothing is changed: $WhatIfPreference reaches both helper functions.

        Returns one object per right with Target, Account, Change ('Added'
        or 'Unchanged') and Detail.

    .PARAMETER Account
        The service account, as DOMAIN\name, for example 'BAR\svc-psbar'.

    .PARAMETER Path
        The folders that need Modify rights, for example the DataPath and
        LogPath of the configuration.

    .PARAMETER RemoteManagement
        Also make the account a member of Remote Management Users.

    .EXAMPLE
        Grant-PSBarServiceAccess -Account 'BAR\svc-psbar' -Path 'C:\ProgramData\PSBar\data', 'C:\ProgramData\PSBar\logs' -RemoteManagement

        What Install-PSBar does on a bar location.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Account,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string[]]$Path,

        [switch]$RemoteManagement
    )

    if ($RemoteManagement) {
        Add-PSBarRemoteManagementMember -Account $Account -ErrorAction Stop
    }
    foreach ($folder in $Path) {
        Set-PSBarFolderPermission -Path $folder -Account $Account -ErrorAction Stop
    }
}
