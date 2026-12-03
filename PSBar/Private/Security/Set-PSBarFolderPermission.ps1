function Set-PSBarFolderPermission {
    <#
    .SYNOPSIS
        Gives one account Modify rights on one folder, when it does not have them yet.

    .DESCRIPTION
        Makes sure the account has an explicit Allow rule with Modify rights
        on the folder, inherited by every subfolder and file in it
        (ContainerInherit and ObjectInherit). Modify is read, write, create
        and delete, without changing permissions or taking ownership: what
        SQLite needs for the database and its journal file, and what the log
        needs for its files.

        Idempotent: when such a rule exists already, nothing is written. A
        rule with fewer rights (for example only Read) is not enough; then
        Modify is added. Other rules on the folder are never changed.

        The account is translated to its SID first, so an account that does
        not exist gives a clear error before anything is changed. A folder
        that does not exist yet is made. Supports -WhatIf.

        Returns one object with Target (the folder), Account, Change ('Added'
        or 'Unchanged') and Detail.

    .PARAMETER Path
        The folder.

    .PARAMETER Account
        The account, as DOMAIN\name, for example 'BAR\svc-psbar'.

    .EXAMPLE
        Set-PSBarFolderPermission -Path 'C:\ProgramData\PSBar\data' -Account 'BAR\svc-psbar'

        Gives BAR\svc-psbar Modify rights on the data folder.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([PSCustomObject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Account
    )

    try {
        $sid = (New-Object -TypeName System.Security.Principal.NTAccount -ArgumentList $Account).Translate([System.Security.Principal.SecurityIdentifier])
    }
    catch {
        throw "The account '$Account' was not found, so no rights were given on ${Path}: $($_.Exception.Message)"
    }

    $result = [PSCustomObject]@{ Target = $Path; Account = $Account; Change = 'Unchanged'; Detail = 'Modify' }

    if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
        if (-not $PSCmdlet.ShouldProcess($Path, 'Create folder')) { return }
        try {
            $null = New-Item -Path $Path -ItemType Directory -Force -Confirm:$false -ErrorAction Stop
        }
        catch {
            throw "Could not create the folder ${Path}: $($_.Exception.Message)"
        }
    }

    try {
        $acl = Get-Acl -LiteralPath $Path -ErrorAction Stop
    }
    catch {
        throw "Could not read the permissions of ${Path}: $($_.Exception.Message)"
    }

    $modify      = [System.Security.AccessControl.FileSystemRights]::Modify
    $inheritance = [System.Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit'
    # Only explicit rules (not inherited from a parent), with the SID as identity.
    $present = @($acl.GetAccessRules($true, $false, [System.Security.Principal.SecurityIdentifier]) | Where-Object {
            ($_.IdentityReference.Value -eq $sid.Value) -and
            ($_.AccessControlType -eq [System.Security.AccessControl.AccessControlType]::Allow) -and
            (($_.FileSystemRights -band $modify) -eq $modify) -and
            (($_.InheritanceFlags -band $inheritance) -eq $inheritance)
        })
    if ($present.Count -gt 0) {
        Write-Verbose "$Account already has Modify rights on $Path."
        return $result
    }

    if (-not $PSCmdlet.ShouldProcess($Path, "Give $Account Modify rights (this folder, subfolders and files)")) { return }

    $rule = New-Object -TypeName System.Security.AccessControl.FileSystemAccessRule -ArgumentList @(
        $sid, $modify, $inheritance, [System.Security.AccessControl.PropagationFlags]::None,
        [System.Security.AccessControl.AccessControlType]::Allow
    )
    $acl.AddAccessRule($rule)
    try {
        Set-Acl -LiteralPath $Path -AclObject $acl -ErrorAction Stop
    }
    catch {
        throw "Could not give $Account Modify rights on ${Path}: $($_.Exception.Message)"
    }

    $result.Change = 'Added'
    Write-PSBarLog -Message "Gave $Account Modify rights on $Path." -Level Info
    $result
}
