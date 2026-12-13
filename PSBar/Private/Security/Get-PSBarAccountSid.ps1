function Get-PSBarAccountSid {
    <#
    .SYNOPSIS
        Returns the SID of an account, as text.

    .DESCRIPTION
        Looks the account up with System.Security.Principal.NTAccount, which
        asks the local computer and, for DOMAIN\name, the domain. Works for
        users, groups and group managed service accounts (with the $ at the
        end: 'BAR\gmsa-psbar$').

        One place for this lookup, so the functions that give rights to the
        service account (Set-PSBarFolderPermission,
        Add-PSBarRemoteManagementMember, Grant-PSBarBatchLogonRight) resolve
        an account in the same way, and so the tests can replace the lookup
        with a mock for an account that only exists in the lab.

        Throws when the account is not found; the caller adds what it was
        going to do.

    .PARAMETER Account
        The account, as DOMAIN\name, for example 'BAR\svc-psbar'.

    .EXAMPLE
        Get-PSBarAccountSid -Account 'BAR\gmsa-psbar$'

        Returns the SID of the gMSA, for example 'S-1-5-21-...-1105'.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Account
    )

    try {
        (New-Object -TypeName System.Security.Principal.NTAccount -ArgumentList $Account).Translate([System.Security.Principal.SecurityIdentifier]).Value
    }
    catch {
        # Rethrow as a terminating error, so the caller's catch always gets it.
        throw $_.Exception.Message
    }
}
