function Add-PSBarRemoteManagementMember {
    <#
    .SYNOPSIS
        Makes an account a member of the local group Remote Management Users.

    .DESCRIPTION
        Members of the built-in local group Remote Management Users may
        connect with PowerShell Remoting (WinRM) without being an
        administrator. That is all the group grants: no rights on files,
        services or settings.

        The group is found by its well-known SID S-1-5-32-580, not by its
        name, because the name depends on the language of Windows (on a Dutch
        Windows it is called differently).

        A group managed service account ('BAR\gmsa-psbar$') is added by its
        SID, which was just looked up: how the local account cmdlets resolve
        a name that ends with $ is not documented, the SID is unambiguous. A
        user account is added by name, as before.

        Idempotent: an account that is a member already is left alone.
        Get-LocalGroupMember can fail on a group with a member whose account
        was deleted (an unresolvable SID); then the account is added anyway,
        and "already a member" counts as Unchanged. Supports -WhatIf.

        Returns one object with Target ('Remote Management Users'), Account,
        Change ('Added' or 'Unchanged') and Detail.

    .PARAMETER Account
        The account, as DOMAIN\name, for example 'BAR\svc-psbar'.

    .EXAMPLE
        Add-PSBarRemoteManagementMember -Account 'BAR\svc-psbar'

        Lets BAR\svc-psbar connect to this computer with PowerShell Remoting.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([PSCustomObject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Account
    )

    $groupSid = 'S-1-5-32-580'
    $result = [PSCustomObject]@{ Target = 'Remote Management Users'; Account = $Account; Change = 'Unchanged'; Detail = $groupSid }

    try {
        $accountSid = Get-PSBarAccountSid -Account $Account -ErrorAction Stop
    }
    catch {
        throw "The account '$Account' was not found, so it was not added to Remote Management Users: $($_.Exception.Message)"
    }

    $isMember = $false
    try {
        $members  = @(Get-LocalGroupMember -SID $groupSid -ErrorAction Stop)
        $isMember = @($members | Where-Object { ([string]$_.SID -eq $accountSid) -or ([string]$_.Name -eq $Account) }).Count -gt 0
    }
    catch {
        Write-Verbose "The members of Remote Management Users could not be read ($($_.Exception.Message)); adding $Account anyway."
    }
    if ($isMember) {
        Write-Verbose "$Account is already a member of Remote Management Users."
        return $result
    }

    if (-not $PSCmdlet.ShouldProcess('Remote Management Users', "Add member $Account")) { return }
    $member = $Account
    if (Test-PSBarGmsaAccount -Account $Account) { $member = $accountSid }
    try {
        Add-LocalGroupMember -SID $groupSid -Member $member -ErrorAction Stop
    }
    catch {
        if ($_.FullyQualifiedErrorId -like 'MemberExists*') {
            return $result
        }
        throw "Could not add $Account to Remote Management Users: $($_.Exception.Message)"
    }

    $result.Change = 'Added'
    Write-PSBarLog -Message "Added $Account to the local group Remote Management Users." -Level Info
    $result
}
