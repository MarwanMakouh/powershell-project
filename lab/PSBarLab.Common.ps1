#Requires -Version 5.1
<#
    Shared helper functions for the scripts in lab/ that run on the Hyper-V
    host (Invoke-PSBarLabSetup.ps1, Sync-PSBarLabRepo.ps1).

    Load it with dot-sourcing, from the folder of the calling script:
        . (Join-Path -Path $PSScriptRoot -ChildPath 'PSBarLab.Common.ps1')

    It only defines functions; it does nothing by itself. It is not copied to
    the VMs: the scripts inside the VMs do not need it.
#>

function Connect-LabVM {
    <#
    .SYNOPSIS
        Tries to open a PowerShell Direct session to a VM with one account.

    .DESCRIPTION
        Returns an object with Outcome Connected (and the Session),
        InvalidCredential, or Failed (and the Message).

        Every connection, also the very first one with a VM, gets up to three
        attempts, 15 seconds apart. A broken session (PSSessionStateBroken)
        is always retried: the PowerShell Direct service or the user profile
        is still starting.

        "The credential is invalid" is only reported as a wrong password when
        that error comes back: two credential errors in a row. A single
        credential error, or one right after a broken session, is retried.

    .PARAMETER VMName
        Name of the VM in Hyper-V.

    .PARAMETER Credential
        The account to try.

    .EXAMPLE
        $attempt = Connect-LabVM -VMName DC01 -Credential $DomainCredential
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)] [string]$VMName,
        [Parameter(Mandatory = $true)] [pscredential]$Credential
    )

    $maxAttempts  = 3
    $previousKind = 'None'      # None, Broken or Credential
    $message      = ''
    for ($attempt = 1; $attempt -le $maxAttempts; $attempt++) {
        try {
            $session = New-PSSession -VMName $VMName -Credential $Credential -ErrorAction Stop
            return [PSCustomObject]@{ Outcome = 'Connected'; Session = $session; Message = '' }
        }
        catch {
            $message = $_.Exception.Message
            $text    = "$($_.FullyQualifiedErrorId) $message"
            if ($text -match 'PSSessionStateBroken') {
                $kind = 'Broken'
            }
            elseif ($text -match '(?i)credential is invalid|user name or password is incorrect|logon failure') {
                $kind = 'Credential'
            }
            else {
                $kind = 'Other'
            }

            # The credential error came back: now it is a wrong password.
            if (($kind -eq 'Credential') -and ($previousKind -eq 'Credential')) {
                return [PSCustomObject]@{ Outcome = 'InvalidCredential'; Session = $null; Message = $message }
            }
            if ($kind -eq 'Other') {
                return [PSCustomObject]@{ Outcome = 'Failed'; Session = $null; Message = $message }
            }
            if ($attempt -lt $maxAttempts) {
                if ($kind -eq 'Broken') { $reason = 'session broken (service or user profile still starting)' }
                else { $reason = 'credential refused, checking once more' }
                Write-Information "           ${VMName} [$($Credential.UserName)]: $reason on attempt $attempt, retrying in 15 seconds."
                Start-Sleep -Seconds 15
                $previousKind = $kind
            }
        }
    }
    # Out of attempts without a repeated credential error: not proven to be a
    # wrong password.
    return [PSCustomObject]@{ Outcome = 'Failed'; Session = $null; Message = "no session after $maxAttempts attempts: $message" }
}
