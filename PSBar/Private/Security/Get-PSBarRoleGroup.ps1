function Get-PSBarRoleGroup {
    <#
    .SYNOPSIS
        Returns the groups that grant a PSBar role, including higher roles.

    .DESCRIPTION
        Roles are hierarchical: a higher role includes the lower ones. The
        groups that grant a role are therefore the groups of that role and of
        every higher role, from Roles in the configuration:
          Teller   Teller + Manager + Admin groups
          Manager  Manager + Admin groups
          Admin    Admin groups

        Used by Test-PSBarPermission to check a role and by
        Assert-PSBarPermission to tell the user which groups would give it.

    .PARAMETER Role
        Teller, Manager or Admin.

    .EXAMPLE
        Get-PSBarRoleGroup -Role Manager

        Returns 'BAR\PSBar-Managers', 'BAR\PSBar-Admins'.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateSet('Teller', 'Manager', 'Admin')]
        [string]$Role
    )

    $rolesIncluding = @{
        Teller  = @('Teller', 'Manager', 'Admin')
        Manager = @('Manager', 'Admin')
        Admin   = @('Admin')
    }

    $config = Get-PSBarConfig -ErrorAction Stop
    foreach ($grantingRole in $rolesIncluding[$Role]) {
        foreach ($group in @($config.Roles[$grantingRole])) { [string]$group }
    }
}
