function Test-PSBarPermission {
    <#
    .SYNOPSIS
        Returns $true when the current user has a PSBar role.

    .DESCRIPTION
        The roles are hierarchical:
          Teller   granted by the Teller, Manager or Admin groups
          Manager  granted by the Manager or Admin groups
          Admin    granted by the Admin groups

        So an Admin may do everything a Manager may do, and a Manager
        everything a Teller may do.

        Which groups grant a role comes from Roles in the configuration. The
        groups of the user come from Get-PSBarIdentityGroup (the Windows
        token). Group names are compared case-insensitively, like Windows
        does: 'bar\psbar-tellers' is the same group as 'BAR\PSBar-Tellers'.

    .PARAMETER Role
        The role to check: Teller, Manager or Admin.

    .EXAMPLE
        Test-PSBarPermission -Role Manager

        Returns $true for a member of a Manager or Admin group.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateSet('Teller', 'Manager', 'Admin')]
        [string]$Role
    )

    $grantingGroups = @(Get-PSBarRoleGroup -Role $Role)
    $userGroups     = @(Get-PSBarIdentityGroup)

    foreach ($group in $userGroups) {
        # -icontains: explicitly case-insensitive.
        if ($grantingGroups -icontains $group) {
            Write-Verbose "Role '$Role' granted through group '$group'."
            return $true
        }
    }

    Write-Verbose "Role '$Role' not granted: none of the user's groups is in $($grantingGroups -join ', ')."
    return $false
}
