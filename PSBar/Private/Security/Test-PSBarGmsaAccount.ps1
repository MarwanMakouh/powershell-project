function Test-PSBarGmsaAccount {
    <#
    .SYNOPSIS
        Returns $true when an account name is a group managed service account.

    .DESCRIPTION
        The sAMAccountName of a group managed service account (gMSA) ends
        with $, just like that of a computer account: 'BAR\gmsa-psbar$'. A
        user account such as 'BAR\svc-psbar' cannot end with $. PSBar uses
        this rule to choose how the DailyRun task logs on (see
        Register-PSBarTask): a gMSA needs no password, a user account does.

        Only the name is looked at; AD is not asked. A computer account would
        also return $true, but a computer account is never a ServiceAccount
        of PSBar. A gMSA written without the $ ('BAR\gmsa-psbar') is not
        recognized: always write the $.

    .PARAMETER Account
        The account, as DOMAIN\name or name. Empty returns $false.

    .EXAMPLE
        Test-PSBarGmsaAccount -Account 'BAR\gmsa-psbar$'

        Returns $true.

    .EXAMPLE
        Test-PSBarGmsaAccount -Account 'BAR\svc-psbar'

        Returns $false.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [AllowNull()]
        [string]$Account
    )

    # The name part after the domain, without spaces around it: '$' alone is no account.
    $name = ([string]$Account).Trim().Split('\')[-1]
    ($name.Length -gt 1) -and $name.EndsWith('$')
}
