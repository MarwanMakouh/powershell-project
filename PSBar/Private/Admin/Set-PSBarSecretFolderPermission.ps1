function Set-PSBarSecretFolderPermission {
    <#
    .SYNOPSIS
        Limits the secrets folder to SYSTEM, Administrators and the service account.

    .DESCRIPTION
        Gives the folder its own permissions, without inheriting from
        $env:ProgramData\PSBar (where every user may read):

          SYSTEM          Full control
          Administrators  Full control
          ServiceAccount  Modify (when given): it must be able to write its
                          own credential file, and read it later

        Every rule applies to the folder, its subfolders and its files. All
        other rules are removed (Set-PSBarProtectedFolder).

        Idempotent: when the folder already has exactly these rules and no
        inheritance, nothing is written. Changing the permissions needs the
        right to do so: an administrator, or the owner of the folder (the
        account that made it). Follows -WhatIf of the caller.

        Returns $true when the permissions were changed, $false when they were
        correct already.

    .PARAMETER Path
        The secrets folder.

    .PARAMETER ServiceAccount
        The service account, as DOMAIN\name. Omitted: only SYSTEM and
        Administrators.

    .EXAMPLE
        Set-PSBarSecretFolderPermission -Path (Get-PSBarSecretPath) -ServiceAccount 'BAR\svc-psbar'
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Only a wrapper: Set-PSBarProtectedFolder makes the change and calls ShouldProcess itself; -WhatIf of the caller reaches it through $WhatIfPreference.')]
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Path,

        [string]$ServiceAccount
    )

    $fullControl = [System.Security.AccessControl.FileSystemRights]::FullControl
    $modify      = [System.Security.AccessControl.FileSystemRights]::Modify
    $wanted = [ordered]@{
        'S-1-5-18'     = $fullControl   # SYSTEM
        'S-1-5-32-544' = $fullControl   # Administrators
    }
    if (-not [string]::IsNullOrWhiteSpace($ServiceAccount)) {
        try {
            $sid = (New-Object -TypeName System.Security.Principal.NTAccount -ArgumentList $ServiceAccount).Translate([System.Security.Principal.SecurityIdentifier]).Value
        }
        catch {
            throw "The service account '$ServiceAccount' was not found, so the secrets folder was not secured: $($_.Exception.Message)"
        }
        $wanted[$sid] = $modify
    }

    # -WhatIf of the caller reaches Set-PSBarProtectedFolder through $WhatIfPreference.
    try {
        Set-PSBarProtectedFolder -Path $Path -Rule $wanted -ErrorAction Stop
    }
    catch {
        throw ("Could not limit the permissions of ${Path}: $($_.Exception.Message) " +
               'Run Save-PSBarCredential once as administrator, so the folder is secured; after that the service account can save its own credential there.')
    }
}
