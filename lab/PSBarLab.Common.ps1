#Requires -Version 5.1
<#
    Shared helper functions for the scripts in lab/ that run on the Hyper-V
    host (Invoke-PSBarLabSetup.ps1, Sync-PSBarLabRepo.ps1, New-PSBarLabGmsa.ps1).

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
        attempts, 15 seconds apart. A broken session (PSSessionStateBroken,
        or the message "A remote session might have ended") is always
        retried: the PowerShell Direct service or the user profile is still
        starting. When all attempts fail, the message includes the state and
        heartbeat of the VM.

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
            # A broken session does not always carry the error id
            # PSSessionStateBroken: New-PSSession -VMName often reports it as
            # PSSessionOpenFailed with only this message. Both mean the same.
            if ($text -match '(?i)PSSessionStateBroken|remote session might have ended|cannot handle') {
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
    # wrong password. Add what Hyper-V knows about the VM, as a hint.
    $state = 'unknown'
    try {
        $vm = Get-VM -Name $VMName -ErrorAction Stop
        $state = "state $($vm.State), heartbeat $($vm.Heartbeat)"
    }
    catch {
        $state = "Get-VM failed: $($_.Exception.Message)"
    }
    $hint = ('Check that the VM has fully started (heartbeat OkApplicationsHealthy), that the service ' +
             'vmicvmsession runs inside the VM, and that the account can log on (a domain account needs DC01 running).')
    return [PSCustomObject]@{
        Outcome = 'Failed'
        Session = $null
        Message = "no session after $maxAttempts attempts ($state): $message $hint"
    }
}

function Select-LabUsableKdsRootKey {
    <#
    .SYNOPSIS
        Returns the KDS root keys that a gMSA can use right now.

    .DESCRIPTION
        Used by New-PSBarLabGmsa.ps1 on DC01, with the output of
        Get-KdsRootKey. A key only counts when all of these hold:

          - it is an object, not $null: @(Get-KdsRootKey) is an array with
            one $null element when there is no key, and $null.EffectiveTime
            -le (Get-Date) is $true in PowerShell, which gave a false
            "usable key already there" in the lab
          - its KeyId is a GUID that is not empty
          - its EffectiveTime is filled in and not later than -Now
          - -TestKey, when given, returns $true for its KeyId (on DC01:
            Test-KdsRootKey). A test that throws counts as $false

        A pure function apart from -TestKey, so a unit test can give it
        empty, future and valid keys without a domain controller.

    .PARAMETER Key
        The keys, as Get-KdsRootKey returns them. $null and an empty list
        are allowed.

    .PARAMETER Now
        The current time. Default: Get-Date.

    .PARAMETER TestKey
        A scriptblock that gets a KeyId (as [guid]) and returns $true when
        the key is valid, for example { param ($id) Test-KdsRootKey -KeyId $id }.

    .EXAMPLE
        Select-LabUsableKdsRootKey -Key @(Get-KdsRootKey) -TestKey { param ($id) Test-KdsRootKey -KeyId $id }
    #>
    [CmdletBinding()]
    param (
        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]]$Key,

        [datetime]$Now = (Get-Date),

        [scriptblock]$TestKey
    )

    foreach ($candidate in @($Key)) {
        if ($null -eq $candidate) { continue }

        $id = [guid]::Empty
        if (-not [guid]::TryParse([string]$candidate.KeyId, [ref]$id) -or ($id -eq [guid]::Empty)) { continue }

        if ($null -eq $candidate.EffectiveTime) { continue }
        $effective = $null
        try { $effective = [datetime]$candidate.EffectiveTime } catch { continue }
        if ($effective -gt $Now) { continue }

        if ($null -ne $TestKey) {
            $valid = $false
            try { $valid = [bool](& $TestKey $id) } catch { $valid = $false }
            if (-not $valid) { continue }
        }
        $candidate
    }
}
