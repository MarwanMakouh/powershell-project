function Test-PSBarGmsaPasswordAccess {
    <#
    .SYNOPSIS
        Checks that this computer can retrieve the password of a gMSA.

    .DESCRIPTION
        Runs Test-ADServiceAccount for the group managed service account. It
        returns True only when the gMSA is installed on this computer
        (Install-ADServiceAccount) and this computer may retrieve its
        password (PrincipalsAllowedToRetrieveManagedPassword). Without that,
        a scheduled task that runs as the gMSA cannot log on.

        Test-ADServiceAccount is in the ActiveDirectory module (the Windows
        feature RSAT-AD-PowerShell). When that module is not there, the
        check cannot be done: that is reported as not usable, with the
        reason.

        Returns one object with Account, Usable ($true or $false) and Reason
        (empty when usable).

    .PARAMETER Account
        The gMSA, as DOMAIN\name$, for example 'BAR\gmsa-psbar$'.

    .EXAMPLE
        Test-PSBarGmsaPasswordAccess -Account 'BAR\gmsa-psbar$'

        Usable is $true on PSBAR-CENTRAL after lab/New-PSBarLabGmsa.ps1.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Account
    )

    $result = [PSCustomObject]@{ Account = $Account; Usable = $false; Reason = '' }

    if ($null -eq (Get-Module -Name ActiveDirectory -ListAvailable -ErrorAction SilentlyContinue)) {
        $result.Reason = 'the ActiveDirectory module is not installed (Install-WindowsFeature RSAT-AD-PowerShell), so Test-ADServiceAccount could not run'
        return $result
    }

    # Test-ADServiceAccount wants the name without the domain: 'gmsa-psbar$'.
    $identity = $Account.Split('\')[-1]
    $warnings = @()
    try {
        Import-Module -Name ActiveDirectory -ErrorAction Stop -Verbose:$false
        $result.Usable = [bool](Test-ADServiceAccount -Identity $identity -WarningVariable warnings -WarningAction SilentlyContinue -ErrorAction Stop)
    }
    catch {
        $result.Reason = "Test-ADServiceAccount failed: $($_.Exception.Message)"
        return $result
    }
    if (-not $result.Usable) {
        $result.Reason = 'Test-ADServiceAccount returned False'
        if (@($warnings).Count -gt 0) {
            $result.Reason += ': ' + ((@($warnings) | ForEach-Object { "$_" }) -join ' ')
        }
    }
    $result
}
