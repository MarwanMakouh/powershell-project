#Requires -Version 5.1
<#
.SYNOPSIS
    Creates the group managed service account gmsa-psbar in the lab and
    installs it on PSBAR-CENTRAL.

.DESCRIPTION
    Runs on the Hyper-V host, as administrator. Works inside the VMs with
    PowerShell Direct (New-PSSession -VMName), with the same retries on
    PSSessionStateBroken as the other lab scripts (Connect-LabVM in
    PSBarLab.Common.ps1).

    A group managed service account (gMSA) is an AD account whose password
    is generated and rotated by the domain controllers. Only the computers
    listed in PrincipalsAllowedToRetrieveManagedPassword may read it. Nobody
    types or stores a password, so a scheduled task can run as this account
    without a password in the task.

    On DC01:
      1  the service kdssvc (Microsoft Key Distribution Service) running,
         and a KDS root key when there is no usable one yet. The domain
         controllers derive the gMSA passwords from it. A key only counts
         as usable with a KeyId, an EffectiveTime in the past and
         Test-KdsRootKey True (Select-LabUsableKdsRootKey); the summary
         shows that KeyId and EffectiveTime
      2  the gMSA gmsa-psbar, with DNSHostName gmsa-psbar.bar.lab, in
         OU=ServiceAccounts,OU=PSBar, and only PSBAR-CENTRAL$ allowed to
         retrieve its password. An existing account with another DNSHostName,
         or without PSBAR-CENTRAL$, is corrected
      3  gmsa-psbar member of PSBar-Managers: the daily run needs the Manager
         role, just like svc-psbar

    On PSBAR-CENTRAL:
      4  the Windows feature RSAT-AD-PowerShell (the ActiveDirectory module
         with Install-ADServiceAccount and Test-ADServiceAccount)
      5  klist -li 0x3e7 purge: removes the Kerberos tickets of the computer
         account, so it gets new ones
      6  Install-ADServiceAccount gmsa-psbar
      7  Test-ADServiceAccount gmsa-psbar must return True; otherwise the
         script stops with a list of what to check

    Idempotent: every step first reads the state and skips what is already
    right. When Test-ADServiceAccount already returns True, steps 5 and 6 are
    skipped.

    The OU ServiceAccounts and the group PSBar-Managers must exist:
    Initialize-PSBarLabDirectory.ps1 (or Invoke-PSBarLabSetup.ps1) creates
    them.

    After every step one line shows Done, Skipped, Failed or WhatIf. At the
    end it returns one object per step: the summary table.

.PARAMETER Credential
    A domain administrator, for example BAR\Administrator. Used for the
    PowerShell Direct sessions to DC01 and PSBAR-CENTRAL.

.EXAMPLE
    $domainAdmin = Get-Credential -UserName 'BAR\Administrator' -Message 'Domain administrator'
    .\lab\New-PSBarLabGmsa.ps1 -Credential $domainAdmin

    Creates and installs gmsa-psbar, and shows the summary.

.EXAMPLE
    .\lab\New-PSBarLabGmsa.ps1 -Credential $domainAdmin -WhatIf

    Reads the state on DC01 and PSBAR-CENTRAL and shows per step what would
    happen, without changing anything.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
[OutputType([pscustomobject])]
param (
    [Parameter(Mandatory = $true)]
    [ValidateNotNull()]
    [pscredential]$Credential
)

# Show progress messages by default, unless the caller chose otherwise.
if (-not $PSBoundParameters.ContainsKey('InformationAction')) {
    $InformationPreference = 'Continue'
}

# --- Lab plan (see docs/lab.md) --------------------------------------------------
$dcName       = 'DC01'
$centralName  = 'PSBAR-CENTRAL'
$gmsaName     = 'gmsa-psbar'
$gmsaDnsName  = 'gmsa-psbar.bar.lab'
$groupName    = 'PSBar-Managers'
$isWhatIf     = [bool]$WhatIfPreference

$script:results = New-Object -TypeName 'System.Collections.Generic.List[object]'

# --- Helper functions ------------------------------------------------------------

function Add-GmsaResult {
    <#
    .SYNOPSIS
        Records the result of a step and shows it as one line.

    .PARAMETER Step
        Number and name of the step.

    .PARAMETER VMName
        The VM the step ran on.

    .PARAMETER Status
        Done, Skipped, Failed or WhatIf.

    .PARAMETER Detail
        Short explanation.

    .EXAMPLE
        Add-GmsaResult -Step '1 KDS root key' -VMName DC01 -Status Skipped -Detail 'already there'
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)] [string]$Step,
        [Parameter(Mandatory = $true)] [string]$VMName,
        [Parameter(Mandatory = $true)] [ValidateSet('Done', 'Skipped', 'Failed', 'WhatIf')] [string]$Status,
        [AllowEmptyString()] [string]$Detail = ''
    )

    $script:results.Add([PSCustomObject]@{ Step = $Step; VM = $VMName; Status = $Status; Detail = $Detail })
    $line = '[{0,-7}] {1} | {2} | {3}' -f $Status, $Step, $VMName, $Detail
    if ($Status -eq 'Failed') {
        Write-Warning $line
    }
    else {
        Write-Information $line
    }
}

function Invoke-GmsaStep {
    <#
    .SYNOPSIS
        Runs one step in a VM and records its result.

    .DESCRIPTION
        The scriptblock runs in the PowerShell Direct session and returns an
        object with Status and Detail. When it throws, the step is recorded
        as Failed and the error goes on to the caller, which stops the
        script: the next steps depend on this one.

    .PARAMETER Session
        The PowerShell Direct session.

    .PARAMETER VMName
        The VM of the session, for the summary.

    .PARAMETER Step
        Number and name of the step.

    .PARAMETER ScriptBlock
        The work inside the VM.

    .PARAMETER ArgumentList
        Arguments for the scriptblock.

    .EXAMPLE
        Invoke-GmsaStep -Session $dcSession -VMName DC01 -Step '1 KDS root key' -ScriptBlock { ... } -ArgumentList $isWhatIf
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)] [System.Management.Automation.Runspaces.PSSession]$Session,
        [Parameter(Mandatory = $true)] [string]$VMName,
        [Parameter(Mandatory = $true)] [string]$Step,
        [Parameter(Mandatory = $true)] [scriptblock]$ScriptBlock,
        [object[]]$ArgumentList = @()
    )

    try {
        $outcome = Invoke-Command -Session $Session -ScriptBlock $ScriptBlock -ArgumentList $ArgumentList -ErrorAction Stop
    }
    catch {
        Add-GmsaResult -Step $Step -VMName $VMName -Status Failed -Detail $_.Exception.Message
        throw "Step '$Step' on $VMName failed: $($_.Exception.Message)"
    }
    Add-GmsaResult -Step $Step -VMName $VMName -Status $outcome.Status -Detail $outcome.Detail
    $outcome
}

function New-GmsaSession {
    <#
    .SYNOPSIS
        Opens a PowerShell Direct session with the domain account.

    .PARAMETER VMName
        Name of the VM in Hyper-V.

    .EXAMPLE
        $session = New-GmsaSession -VMName DC01
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)] [string]$VMName
    )

    $connection = Connect-LabVM -VMName $VMName -Credential $Credential
    if ($connection.Outcome -eq 'InvalidCredential') {
        throw "The account $($Credential.UserName) is not accepted by $VMName. Check the user name and password."
    }
    if ($connection.Outcome -ne 'Connected') {
        throw "Could not connect to $VMName with PowerShell Direct: $($connection.Message)"
    }
    $connection.Session
}

# --- Checks on the host ----------------------------------------------------------
$identity  = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object -TypeName Security.Principal.WindowsPrincipal -ArgumentList $identity
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'This script must be run as administrator on the Hyper-V host. Start PowerShell with "Run as administrator".'
}
if ($null -eq (Get-Command -Name Get-VM -Module Hyper-V -ErrorAction SilentlyContinue)) {
    throw 'The Hyper-V PowerShell module is not available. Run this script on the Hyper-V host.'
}

$commonScript = Join-Path -Path $PSScriptRoot -ChildPath 'PSBarLab.Common.ps1'
if (-not (Test-Path -Path $commonScript -PathType Leaf)) {
    throw "Missing $commonScript. Keep all files of the lab folder together."
}
. $commonScript

foreach ($name in @($dcName, $centralName)) {
    try {
        $vm = Get-VM -Name $name -ErrorAction Stop
    }
    catch {
        throw "VM '$name' does not exist in Hyper-V."
    }
    if ($vm.State -ne 'Running') {
        throw "VM '$name' is $($vm.State). Start it first: Start-VM -Name $name"
    }
}

# --- Main ------------------------------------------------------------------------
$dcSession      = $null
$centralSession = $null
$failed         = $false
try {
    $dcSession = New-GmsaSession -VMName $dcName

    # --- 1. KDS root key -----------------------------------------------------------
    # The filter of usable keys is a function of PSBarLab.Common.ps1, sent as
    # text: the VM does not have that file. It is tested in Tests/Unit/LabGmsa.Tests.ps1.
    $selectKeyText = ${function:Select-LabUsableKdsRootKey}.ToString()
    $null = Invoke-GmsaStep -Session $dcSession -VMName $dcName -Step '1 KDS root key' -ArgumentList $isWhatIf, $selectKeyText -ScriptBlock {
        param ($whatIf, $selectKeyText)
        $selectKey = [scriptblock]::Create($selectKeyText)
        $testKey   = { param ($id) Test-KdsRootKey -KeyId $id -ErrorAction Stop }
        $notes     = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $changed   = $false

        # The Microsoft Key Distribution Service: it derives the gMSA passwords
        # from the root key. Its startup type is Manual, so it can be stopped.
        $service = Get-Service -Name kdssvc -ErrorAction Stop
        if ($service.Status -ne 'Running') {
            $before = [string]$service.Status
            if ($whatIf) {
                $notes.Add("service kdssvc is $before, would start it")
            }
            else {
                Start-Service -Name kdssvc -ErrorAction Stop
                $service.WaitForStatus('Running', [TimeSpan]::FromSeconds(30))
                $notes.Add("service kdssvc was $before, started")
                $changed = $true
            }
        }

        # Only a key with a KeyId, an EffectiveTime in the past and
        # Test-KdsRootKey True counts. @(Get-KdsRootKey) is @($null) when there
        # is no key at all: that must not count as a usable key.
        $keys   = @(Get-KdsRootKey -ErrorAction Stop)
        $usable = @(& $selectKey -Key $keys -Now (Get-Date) -TestKey $testKey)
        if ($usable.Count -gt 0) {
            $key = $usable[0]
            $notes.Add(('usable KDS root key {0}, effective since {1:yyyy-MM-ddTHH:mm:ssZ}, Test-KdsRootKey True' -f $key.KeyId, ([datetime]$key.EffectiveTime).ToUniversalTime()))
            $status = 'Skipped'
            if ($changed) { $status = 'Done' }
            return [PSCustomObject]@{ Status = $status; Detail = ($notes -join '; ') }
        }

        $found = @($keys | Where-Object { $null -ne $_ }).Count
        if ($whatIf) {
            $notes.Add("would add a KDS root key, effective 10 hours ago ($found key(s) found, none usable)")
            return [PSCustomObject]@{ Status = 'WhatIf'; Detail = ($notes -join '; ') }
        }
        # LAB ONLY, with a single domain controller. A new KDS root key only
        # becomes usable after 10 hours by default, so that it has replicated
        # to every domain controller before any of them derives a gMSA
        # password from it. Here there is only DC01, so an effective time 10
        # hours in the past is safe. In production: run Add-KdsRootKey
        # -EffectiveImmediately and wait 10 hours before creating the gMSA.
        $keyId = Add-KdsRootKey -EffectiveTime ((Get-Date).AddHours(-10)) -ErrorAction Stop
        if (-not [bool](& $testKey ([guid]"$keyId"))) {
            throw "KDS root key $keyId was added, but Test-KdsRootKey does not accept it. Check the service kdssvc and the event logs of DC01."
        }
        $notes.Add("KDS root key $keyId added, effective 10 hours ago (lab with one domain controller), Test-KdsRootKey True")
        [PSCustomObject]@{ Status = 'Done'; Detail = ($notes -join '; ') }
    }

    # --- 2. The gMSA ---------------------------------------------------------------
    $null = Invoke-GmsaStep -Session $dcSession -VMName $dcName -Step "2 gMSA $gmsaName" -ArgumentList $gmsaName, $gmsaDnsName, $centralName, $isWhatIf -ScriptBlock {
        param ($name, $dnsName, $computerName, $whatIf)
        Import-Module -Name ActiveDirectory -ErrorAction Stop

        try {
            $computer = Get-ADComputer -Identity $computerName -ErrorAction Stop
        }
        catch {
            throw "computer account $computerName not found in AD: join it to the domain first (Join-PSBarLabDomain.ps1)."
        }

        $account = Get-ADServiceAccount -Filter "Name -eq '$name'" -Properties DNSHostName, PrincipalsAllowedToRetrieveManagedPassword -ErrorAction Stop
        if ($null -eq $account) {
            $ouPath = 'OU=ServiceAccounts,OU=PSBar,{0}' -f (Get-ADDomain -ErrorAction Stop).DistinguishedName
            try {
                $null = Get-ADOrganizationalUnit -Identity $ouPath -ErrorAction Stop
            }
            catch {
                throw "OU $ouPath not found: run Initialize-PSBarLabDirectory.ps1 on DC01 first."
            }
            if ($whatIf) {
                return [PSCustomObject]@{ Status = 'WhatIf'; Detail = "would create $name in $ouPath, password readable by $computerName`$" }
            }
            New-ADServiceAccount -Name $name -DNSHostName $dnsName -Path $ouPath `
                -PrincipalsAllowedToRetrieveManagedPassword $computer `
                -Description 'PSBar: runs the daily run on PSBAR-CENTRAL (gMSA)' -ErrorAction Stop
            return [PSCustomObject]@{ Status = 'Done'; Detail = "created in $ouPath, password readable by $computerName`$" }
        }

        # It exists: correct what differs from the plan.
        $allowed  = @($account.PrincipalsAllowedToRetrieveManagedPassword)
        $changes  = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $settings = @{}
        if ($account.DNSHostName -ne $dnsName) {
            $changes.Add("DNSHostName '$($account.DNSHostName)' -> '$dnsName'")
            $settings['DNSHostName'] = $dnsName
        }
        if ($allowed -notcontains $computer.DistinguishedName) {
            $changes.Add("$computerName`$ added to PrincipalsAllowedToRetrieveManagedPassword")
            # The parameter replaces the whole list, so keep the existing ones.
            $settings['PrincipalsAllowedToRetrieveManagedPassword'] = @($allowed) + $computer.DistinguishedName
        }
        if ($changes.Count -eq 0) {
            return [PSCustomObject]@{ Status = 'Skipped'; Detail = "already there, DNSHostName $dnsName, password readable by $computerName`$" }
        }
        if ($whatIf) {
            return [PSCustomObject]@{ Status = 'WhatIf'; Detail = "would correct: $($changes -join '; ')" }
        }
        Set-ADServiceAccount -Identity $account @settings -ErrorAction Stop
        [PSCustomObject]@{ Status = 'Done'; Detail = "corrected: $($changes -join '; ')" }
    }

    # --- 3. Member of PSBar-Managers -----------------------------------------------
    $null = Invoke-GmsaStep -Session $dcSession -VMName $dcName -Step "3 Member of $groupName" -ArgumentList $gmsaName, $groupName, $isWhatIf -ScriptBlock {
        param ($name, $group, $whatIf)
        Import-Module -Name ActiveDirectory -ErrorAction Stop
        try {
            $adGroup = Get-ADGroup -Identity $group -ErrorAction Stop
        }
        catch {
            throw "group $group not found: run Initialize-PSBarLabDirectory.ps1 on DC01 first."
        }
        $account = Get-ADServiceAccount -Filter "Name -eq '$name'" -Properties MemberOf -ErrorAction Stop
        if ($null -eq $account) {
            if ($whatIf) {
                return [PSCustomObject]@{ Status = 'WhatIf'; Detail = "would add $name (created in step 2) to $group" }
            }
            throw "$name not found, although step 2 created it."
        }
        if (@($account.MemberOf) -contains $adGroup.DistinguishedName) {
            return [PSCustomObject]@{ Status = 'Skipped'; Detail = "$name is already a member of $group" }
        }
        if ($whatIf) {
            return [PSCustomObject]@{ Status = 'WhatIf'; Detail = "would add $name to $group" }
        }
        Add-ADGroupMember -Identity $adGroup -Members $account -ErrorAction Stop
        [PSCustomObject]@{ Status = 'Done'; Detail = "$name added to $group" }
    }

    Remove-PSSession -Session $dcSession -WhatIf:$false
    $dcSession = $null
    $centralSession = New-GmsaSession -VMName $centralName

    # --- 4. RSAT-AD-PowerShell -----------------------------------------------------
    $rsat = Invoke-GmsaStep -Session $centralSession -VMName $centralName -Step '4 RSAT-AD-PowerShell' -ArgumentList $isWhatIf -ScriptBlock {
        param ($whatIf)
        $feature = Get-WindowsFeature -Name RSAT-AD-PowerShell -ErrorAction Stop
        if ($feature.Installed) {
            return [PSCustomObject]@{ Status = 'Skipped'; Detail = 'already installed' }
        }
        if ($whatIf) {
            return [PSCustomObject]@{ Status = 'WhatIf'; Detail = 'would install the Windows feature RSAT-AD-PowerShell' }
        }
        $result = Install-WindowsFeature -Name RSAT-AD-PowerShell -ErrorAction Stop
        if (-not $result.Success) {
            throw "Install-WindowsFeature RSAT-AD-PowerShell did not succeed (exit code $($result.ExitCode))."
        }
        [PSCustomObject]@{ Status = 'Done'; Detail = "installed (restart needed: $($result.RestartNeeded))" }
    }

    # Already installed and working? Then steps 5 and 6 have nothing to do.
    # Under -WhatIf without the feature, the module is not there to ask.
    $alreadyWorks = $false
    if ($rsat.Status -ne 'WhatIf') {
        $alreadyWorks = Invoke-Command -Session $centralSession -ArgumentList $gmsaName -ErrorAction Stop -ScriptBlock {
            param ($name)
            Import-Module -Name ActiveDirectory -ErrorAction Stop
            try {
                [bool](Test-ADServiceAccount -Identity $name -WarningAction SilentlyContinue -ErrorAction Stop)
            }
            catch {
                $false
            }
        }
    }

    if ($alreadyWorks) {
        Add-GmsaResult -Step '5 Kerberos tickets' -VMName $centralName -Status Skipped -Detail 'not needed: the gMSA already works here'
        Add-GmsaResult -Step "6 Install-ADServiceAccount" -VMName $centralName -Status Skipped -Detail "$gmsaName is already installed"
        Add-GmsaResult -Step "7 Test-ADServiceAccount" -VMName $centralName -Status Done -Detail 'True'
    }
    elseif ($isWhatIf) {
        Add-GmsaResult -Step '5 Kerberos tickets' -VMName $centralName -Status WhatIf -Detail 'would run klist -li 0x3e7 purge'
        Add-GmsaResult -Step "6 Install-ADServiceAccount" -VMName $centralName -Status WhatIf -Detail "would install $gmsaName"
        Add-GmsaResult -Step "7 Test-ADServiceAccount" -VMName $centralName -Status WhatIf -Detail 'would check that it returns True'
    }
    else {
        # --- 5. New Kerberos tickets for the computer account ----------------------
        # 0x3e7 is the logon session of SYSTEM, in which the computer account
        # holds its Kerberos tickets. Its group memberships and rights are in
        # those tickets; a ticket from before the change does not have them.
        # Purging makes PSBAR-CENTRAL$ request new ones, without a restart.
        # Here PSBAR-CENTRAL$ itself is allowed to read the password, so this
        # matters most when the right comes through a group the computer was
        # just added to; for a direct right it is a precaution that costs
        # nothing.
        $null = Invoke-GmsaStep -Session $centralSession -VMName $centralName -Step '5 Kerberos tickets' -ScriptBlock {
            $output = & klist.exe -li 0x3e7 purge 2>&1
            if ($LASTEXITCODE -ne 0) {
                throw "klist -li 0x3e7 purge failed (exit code $LASTEXITCODE): $($output -join ' ')"
            }
            [PSCustomObject]@{ Status = 'Done'; Detail = 'tickets of the computer account purged (klist -li 0x3e7 purge)' }
        }

        # --- 6. Install-ADServiceAccount -------------------------------------------
        $null = Invoke-GmsaStep -Session $centralSession -VMName $centralName -Step '6 Install-ADServiceAccount' -ArgumentList $gmsaName -ScriptBlock {
            param ($name)
            Import-Module -Name ActiveDirectory -ErrorAction Stop
            Install-ADServiceAccount -Identity $name -ErrorAction Stop
            [PSCustomObject]@{ Status = 'Done'; Detail = "$name installed" }
        }

        # --- 7. Test-ADServiceAccount ----------------------------------------------
        $null = Invoke-GmsaStep -Session $centralSession -VMName $centralName -Step '7 Test-ADServiceAccount' -ArgumentList $gmsaName, $centralName, $dcName -ScriptBlock {
            param ($name, $computerName, $dc)
            Import-Module -Name ActiveDirectory -ErrorAction Stop
            $warnings = @()
            $reason   = ''
            try {
                $ok = [bool](Test-ADServiceAccount -Identity $name -WarningVariable warnings -WarningAction SilentlyContinue -ErrorAction Stop)
            }
            catch {
                $ok     = $false
                $reason = $_.Exception.Message
            }
            if ($ok) {
                return [PSCustomObject]@{ Status = 'Done'; Detail = 'True' }
            }
            if ((-not $reason) -and (@($warnings).Count -gt 0)) { $reason = (@($warnings) | ForEach-Object { "$_" }) -join ' ' }
            if (-not $reason) { $reason = 'it returned False' }
            throw ("Test-ADServiceAccount $name did not return True on ${computerName}: $reason " +
                   "Check: (1) on ${dc}: Get-KdsRootKey shows a key whose EffectiveTime is in the past; " +
                   "(2) on ${dc}: (Get-ADServiceAccount $name -Properties PrincipalsAllowedToRetrieveManagedPassword).PrincipalsAllowedToRetrieveManagedPassword contains ${computerName}; " +
                   "(3) on ${computerName}: nltest /sc_verify:bar.lab reports a working secure channel, and w32tm /stripchart /computer:$dc /samples:1 shows less than 5 minutes difference (Kerberos); " +
                   "(4) restart $computerName, so the computer account certainly has new Kerberos tickets, and run this script again; " +
                   "(5) when it keeps failing only from the Hyper-V host: log on to $computerName and run Install-ADServiceAccount $name and Test-ADServiceAccount $name there. " +
                   'A PowerShell Direct session may not pass its credentials on to the domain controller (the Kerberos second hop).')
        }
    }
}
catch {
    $failed  = $true
    $message = $_.Exception.Message
    # An error outside a step (for example the connection) is not in the table yet.
    if (@($script:results | Where-Object { $_.Status -eq 'Failed' }).Count -eq 0) {
        Add-GmsaResult -Step 'Connect' -VMName '(host)' -Status Failed -Detail $message
    }
}
finally {
    if ($null -ne $dcSession) { Remove-PSSession -Session $dcSession -WhatIf:$false }
    if ($null -ne $centralSession) { Remove-PSSession -Session $centralSession -WhatIf:$false }
}

# --- Summary ---------------------------------------------------------------------
Write-Information ' '
if ($failed) {
    Write-Information ($script:results | Format-Table -AutoSize -Wrap | Out-String -Width 220)
    throw "gMSA setup failed: $message"
}
if ($isWhatIf) {
    Write-Information 'WhatIf: nothing was changed.'
}
else {
    Write-Information "gMSA setup finished: $gmsaName works on $centralName."
}
$script:results
