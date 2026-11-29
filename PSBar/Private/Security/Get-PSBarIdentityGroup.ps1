function Get-PSBarIdentityGroup {
    <#
    .SYNOPSIS
        Returns the group names of the current user, from the Windows token.

    .DESCRIPTION
        Reads the groups from the access token of the current session
        ([Security.Principal.WindowsIdentity]::GetCurrent().Groups) and
        translates every SID to a name such as 'BAR\PSBar-Tellers' or
        'BUILTIN\Users'.

        The token already contains every group the user is a member of,
        nested groups included, and both domain and local groups. No
        ActiveDirectory module and no query to a domain controller is needed.

        A SID that cannot be translated (IdentityNotMappedException, for
        example a deleted group) is skipped.

        A separate function, so tests can mock the groups of the user.

    .EXAMPLE
        Get-PSBarIdentityGroup

        Returns for example 'BAR\Domain Users', 'BAR\PSBar-Tellers',
        'BUILTIN\Users'.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param ()

    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    foreach ($sid in $identity.Groups) {
        try {
            $sid.Translate([Security.Principal.NTAccount]).Value
        }
        catch [Security.Principal.IdentityNotMappedException] {
            Write-Verbose "Group SID $($sid.Value) could not be translated to a name and is skipped."
        }
    }
}
