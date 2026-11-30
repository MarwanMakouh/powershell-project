#Requires -Version 5.1
<#
.SYNOPSIS
    Configures the whole PSBar lab from the Hyper-V host, from four freshly
    installed VMs to a working bar.lab domain.

.DESCRIPTION
    Runs on the Hyper-V host, as administrator. Calls the existing scripts in
    this folder inside the VMs with PowerShell Direct (no network needed),
    after copying them to C:\lab on each VM.

    Phases, in this order:
      0  Preflight: administrator, Hyper-V module, the four VMs exist and run;
         then LocalCredential and DomainCredential are tested separately, so
         a wrong password is reported at the start with the account
      1  DC01: base configuration (Set-PSBarLabHost.ps1), restart if needed
      2  DC01: promotion to domain controller (Install-PSBarLabDomain.ps1)
      3  DC01: wait until Get-ADDomain answers (at most 20 minutes)
      4  DC01: DNS forwarders 1.1.1.1 and 8.8.8.8, when missing
      5  DC01: OUs, groups and accounts (Initialize-PSBarLabDirectory.ps1)
      6  PSBAR-CENTRAL, PSBAR-CAFE, PSBAR-AFD1: base configuration, then one
         restart for all VMs that need it
      7  The same three: domain join (Join-PSBarLabDomain.ps1), then restart
      8  Verification from the host, per VM: name, IP address, member of
         bar.lab, DNS resolution of bar.lab and powershellgallery.com

    Idempotent: every phase first reads the state of the VM and skips what
    was already done, so the script can continue on a half configured lab.

    Accounts: every connection is tried with -DomainCredential first and
    falls back to -LocalCredential when that logon is refused. So DC01 after
    its promotion and the other VMs after the join use the domain account,
    and before that the local account.

    Fully non-interactive. Restarts are done by this script with
    Restart-VM -Type Reboot (a clean shutdown and start of Windows inside
    the VM), always followed by waiting for the heartbeat.

    After every phase one line shows Done, Skipped or Failed; at the end a
    summary table. A transcript is written to lab\logs.

    Windows Server itself must already be installed on the four VMs, by hand,
    with the same local Administrator password on all four.

.PARAMETER LocalCredential
    The local Administrator of the VMs (the same password on all four).

.PARAMETER DomainCredential
    BAR\Administrator. Its password must be the local Administrator password
    of DC01: the promotion turns that account into the domain administrator.

.PARAMETER DsrmPassword
    DSRM password for DC01, as a SecureString.

.PARAMETER ServiceAccountPassword
    Password for the new account svc-psbar, as a SecureString.

.PARAMETER TellerPassword
    Password for the new test user test.teller, as a SecureString.

.PARAMETER ManagerPassword
    Password for the new test user test.manager, as a SecureString.

.EXAMPLE
    $local  = Get-Credential -UserName 'Administrator' -Message 'Local Administrator of the VMs'
    $domain = Get-Credential -UserName 'BAR\Administrator' -Message 'Domain administrator'
    $dsrm   = Read-Host -Prompt 'DSRM password' -AsSecureString
    $svc    = Read-Host -Prompt 'Password svc-psbar' -AsSecureString
    $tel    = Read-Host -Prompt 'Password test.teller' -AsSecureString
    $man    = Read-Host -Prompt 'Password test.manager' -AsSecureString
    .\lab\Invoke-PSBarLabSetup.ps1 -LocalCredential $local -DomainCredential $domain -DsrmPassword $dsrm `
        -ServiceAccountPassword $svc -TellerPassword $tel -ManagerPassword $man

    Configures the whole lab.

.EXAMPLE
    .\lab\Invoke-PSBarLabSetup.ps1 -LocalCredential $local -DomainCredential $domain -DsrmPassword $dsrm `
        -ServiceAccountPassword $svc -TellerPassword $tel -ManagerPassword $man -WhatIf

    Reads the state of every VM and shows per phase what would happen,
    without copying, running or restarting anything.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter(Mandatory = $true)]
    [ValidateNotNull()]
    [pscredential]$LocalCredential,

    [Parameter(Mandatory = $true)]
    [ValidateNotNull()]
    [pscredential]$DomainCredential,

    [Parameter(Mandatory = $true)]
    [ValidateNotNull()]
    [securestring]$DsrmPassword,

    [Parameter(Mandatory = $true)]
    [ValidateNotNull()]
    [securestring]$ServiceAccountPassword,

    [Parameter(Mandatory = $true)]
    [ValidateNotNull()]
    [securestring]$TellerPassword,

    [Parameter(Mandatory = $true)]
    [ValidateNotNull()]
    [securestring]$ManagerPassword
)

# Show progress messages by default, unless the caller chose otherwise.
if (-not $PSBoundParameters.ContainsKey('InformationAction')) {
    $InformationPreference = 'Continue'
}

# --- Lab plan (see docs/lab.md) --------------------------------------------------
$domainName   = 'bar.lab'
$dcName       = 'DC01'
$memberNames  = @('PSBAR-CENTRAL', 'PSBAR-CAFE', 'PSBAR-AFD1')
$allNames     = @($dcName) + $memberNames
$labAddresses = @{
    'DC01'          = '10.10.10.10'
    'PSBAR-CENTRAL' = '10.10.10.20'
    'PSBAR-CAFE'    = '10.10.10.31'
    'PSBAR-AFD1'    = '10.10.10.32'
}
$gatewayAddress = '10.10.10.1'
$dnsAddress     = '10.10.10.10'
$dnsForwarders  = @('1.1.1.1', '8.8.8.8')
$remoteFolder   = 'C:\lab'
$logFolder      = Join-Path -Path $PSScriptRoot -ChildPath 'logs'

$script:results = New-Object -TypeName 'System.Collections.Generic.List[object]'

# --- Helper functions ------------------------------------------------------------

function Add-LabResult {
    <#
    .SYNOPSIS
        Records the result of a phase for one VM and shows it as one line.

    .PARAMETER Phase
        Number and name of the phase.

    .PARAMETER VMName
        The VM the result is about.

    .PARAMETER Status
        Done, Skipped, Failed, or WhatIf (when run with -WhatIf).

    .PARAMETER Detail
        Short explanation.

    .EXAMPLE
        Add-LabResult -Phase '1 DC01 base configuration' -VMName DC01 -Status Skipped -Detail 'already configured'
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)] [string]$Phase,
        [Parameter(Mandatory = $true)] [string]$VMName,
        [Parameter(Mandatory = $true)] [ValidateSet('Done', 'Skipped', 'Failed', 'WhatIf')] [string]$Status,
        [AllowEmptyString()] [string]$Detail = ''
    )

    $script:results.Add([PSCustomObject]@{ Phase = $Phase; VM = $VMName; Status = $Status; Detail = $Detail })
    $line = '[{0,-7}] {1} | {2} | {3}' -f $Status, $Phase, $VMName, $Detail
    if ($Status -eq 'Failed') {
        Write-Warning $line
    }
    else {
        Write-Information $line
    }
}

function Test-LabSecureStringEqual {
    <#
    .SYNOPSIS
        Returns $true when two SecureStrings contain the same text.

    .DESCRIPTION
        The plain text only exists in memory for the comparison; the
        unmanaged copies are zeroed and freed right after.

    .PARAMETER First
        The first SecureString.

    .PARAMETER Second
        The second SecureString.

    .EXAMPLE
        Test-LabSecureStringEqual -First $LocalCredential.Password -Second $DomainCredential.Password
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory = $true)] [Security.SecureString]$First,
        [Parameter(Mandatory = $true)] [Security.SecureString]$Second
    )

    $bstrFirst  = [IntPtr]::Zero
    $bstrSecond = [IntPtr]::Zero
    try {
        $bstrFirst  = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($First)
        $bstrSecond = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Second)
        return ([Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstrFirst) -ceq
                [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstrSecond))
    }
    finally {
        if ($bstrFirst -ne [IntPtr]::Zero)  { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstrFirst) }
        if ($bstrSecond -ne [IntPtr]::Zero) { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstrSecond) }
    }
}

function Connect-LabVM {
    <#
    .SYNOPSIS
        Tries to open a PowerShell Direct session to a VM with one account.

    .DESCRIPTION
        Returns an object with Outcome Connected (and the Session),
        InvalidCredential, or Failed (and the Message).

        PSSessionStateBroken is retried up to three times, 20 seconds apart:
        on a fresh VM Windows is still creating the user profile, and on an
        idle VM the PowerShell Direct service (vmicvmsession) only starts on
        the incoming connection. This also applies to the very first
        connection with a VM.

        "The credential is invalid" right after a PSSessionStateBroken is
        also retried: while the service starts, Windows can answer that even
        for a correct password. Only a credential error that does NOT follow
        a broken session counts as a wrong password.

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

    $maxAttempts    = 4      # the first attempt plus three retries
    $previousBroken = $false
    for ($attempt = 1; $attempt -le $maxAttempts; $attempt++) {
        try {
            $session = New-PSSession -VMName $VMName -Credential $Credential -ErrorAction Stop
            return [PSCustomObject]@{ Outcome = 'Connected'; Session = $session; Message = '' }
        }
        catch {
            $message  = $_.Exception.Message
            $text     = "$($_.FullyQualifiedErrorId) $message"
            $isBroken = $text -match 'PSSessionStateBroken'
            $isBadCredential = $text -match '(?i)credential is invalid|user name or password is incorrect|logon failure'

            # A credential error that does not follow a broken session: wrong password.
            if ($isBadCredential -and -not $previousBroken) {
                return [PSCustomObject]@{ Outcome = 'InvalidCredential'; Session = $null; Message = $message }
            }

            $isTransient = $isBroken -or ($isBadCredential -and $previousBroken)
            if ($isTransient -and ($attempt -lt $maxAttempts)) {
                if ($isBroken) { $reason = 'session broken (service or user profile still starting)' }
                else { $reason = 'credential refused right after a broken session' }
                Write-Information "           ${VMName} [$($Credential.UserName)]: $reason on attempt $attempt, retrying in 20 seconds."
                Start-Sleep -Seconds 20
                $previousBroken = $isBroken
                continue
            }
            return [PSCustomObject]@{ Outcome = 'Failed'; Session = $null; Message = $message }
        }
    }
}

function New-LabSession {
    <#
    .SYNOPSIS
        Opens a PowerShell Direct session to a VM with the right account.

    .DESCRIPTION
        Tries -DomainCredential first, then -LocalCredential (each with the
        retries of Connect-LabVM): a VM that is a domain controller or a
        domain member accepts the domain account, a VM that is not yet in the
        domain only the local one. When neither works, the error says per
        account why.

    .PARAMETER VMName
        Name of the VM in Hyper-V.

    .EXAMPLE
        $session = New-LabSession -VMName DC01
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)] [string]$VMName
    )

    $reasons = New-Object -TypeName 'System.Collections.Generic.List[string]'
    foreach ($credential in @($DomainCredential, $LocalCredential)) {
        $result = Connect-LabVM -VMName $VMName -Credential $credential
        if ($result.Outcome -eq 'Connected') {
            Write-Verbose "Connected to $VMName as $($credential.UserName)."
            return $result.Session
        }
        if ($result.Outcome -eq 'InvalidCredential') {
            $reasons.Add("$($credential.UserName): rejected (wrong password, or the account does not exist on this VM)")
        }
        else {
            $reasons.Add("$($credential.UserName): $($result.Message)")
        }
    }
    throw "Could not connect to $VMName with PowerShell Direct. $($reasons -join '; ')"
}

function Get-LabVMState {
    <#
    .SYNOPSIS
        Reads the state of a VM that the phases decide on.

    .DESCRIPTION
        Returns the active computer name, the name that becomes active after
        a restart, the IPv4 addresses, default gateways and DNS servers of the
        active adapter, and the domain role and domain.

    .PARAMETER Session
        An open session to the VM.

    .EXAMPLE
        $state = Get-LabVMState -Session $session
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)] [System.Management.Automation.Runspaces.PSSession]$Session
    )

    Invoke-Command -Session $Session -ErrorAction Stop -ScriptBlock {
        $computerSystem = Get-CimInstance -ClassName Win32_ComputerSystem
        $pendingName = (Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\ComputerName\ComputerName').ComputerName
        $adapter = @(Get-NetAdapter | Where-Object { $_.Status -eq 'Up' }) | Select-Object -First 1
        $addresses = @()
        $gateways  = @()
        $dnsServers = @()
        if ($null -ne $adapter) {
            $addresses = @(Get-NetIPAddress -InterfaceIndex $adapter.ifIndex -AddressFamily IPv4 -PolicyStore ActiveStore -ErrorAction SilentlyContinue |
                           ForEach-Object { '{0}/{1}/{2}' -f $_.IPAddress, $_.PrefixLength, $_.PrefixOrigin })
            $gateways = @(Get-NetRoute -InterfaceIndex $adapter.ifIndex -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
                          Select-Object -ExpandProperty NextHop -Unique)
            $dnsServers = @((Get-DnsClientServerAddress -InterfaceIndex $adapter.ifIndex -AddressFamily IPv4).ServerAddresses)
        }
        $vmSessionService = Get-Service -Name vmicvmsession -ErrorAction SilentlyContinue
        if ($null -eq $vmSessionService) { $vmSessionStart = 'NotFound' } else { $vmSessionStart = [string]$vmSessionService.StartType }
        [PSCustomObject]@{
            ActiveName   = $env:COMPUTERNAME
            PendingName  = $pendingName
            DomainRole   = [int]$computerSystem.DomainRole
            Domain       = [string]$computerSystem.Domain
            PartOfDomain = [bool]$computerSystem.PartOfDomain
            Addresses    = $addresses     # 'address/prefix/origin'
            Gateways     = $gateways
            DnsServers   = $dnsServers
            VmSessionStartType = $vmSessionStart   # Automatic, Manual, ... or NotFound
        }
    }
}

function Test-LabBaseConfig {
    <#
    .SYNOPSIS
        Returns $true when Set-PSBarLabHost.ps1 has nothing left to do on a VM.

    .DESCRIPTION
        Same rules as Set-PSBarLabHost.ps1: the name is active (no restart
        pending), one manual IPv4 address with /24, gateway 10.10.10.1, and
        DNS 10.10.10.10 (not checked on DC01), and the PowerShell Direct
        service vmicvmsession starts automatically (when it exists).

    .PARAMETER State
        The result of Get-LabVMState.

    .PARAMETER VMName
        The lab name of the VM.

    .EXAMPLE
        Test-LabBaseConfig -State $state -VMName DC01
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory = $true)] [object]$State,
        [Parameter(Mandatory = $true)] [string]$VMName
    )

    $addresses = @($State.Addresses)
    $gateways  = @($State.Gateways)
    $dns       = @($State.DnsServers)

    $nameOk    = ($State.ActiveName -eq $VMName) -and ($State.PendingName -eq $VMName)
    $addressOk = ($addresses.Count -eq 1) -and ($addresses[0] -eq ('{0}/24/Manual' -f $labAddresses[$VMName]))
    $gatewayOk = ($gateways.Count -eq 1) -and ($gateways[0] -eq $gatewayAddress)
    $dnsOk     = ($VMName -eq $dcName) -or (($dns.Count -eq 1) -and ($dns[0] -eq $dnsAddress))
    $serviceOk = ($State.VmSessionStartType -eq 'Automatic') -or ($State.VmSessionStartType -eq 'NotFound')
    return ($nameOk -and $addressOk -and $gatewayOk -and $dnsOk -and $serviceOk)
}

function Copy-LabScript {
    <#
    .SYNOPSIS
        Copies the lab scripts to C:\lab on a VM.

    .PARAMETER Session
        An open session to the VM.

    .EXAMPLE
        Copy-LabScript -Session $session
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)] [System.Management.Automation.Runspaces.PSSession]$Session
    )

    Invoke-Command -Session $Session -ErrorAction Stop -ArgumentList $remoteFolder -ScriptBlock {
        param ($folder)
        $null = New-Item -Path $folder -ItemType Directory -Force
    }
    $scripts = @(Get-ChildItem -Path $PSScriptRoot -Filter '*.ps1' -File |
                 Where-Object { $_.Name -ne 'Invoke-PSBarLabSetup.ps1' } |
                 ForEach-Object { $_.FullName })
    Copy-Item -ToSession $Session -Path $scripts -Destination $remoteFolder -Force -ErrorAction Stop
}

function Wait-LabVMReady {
    <#
    .SYNOPSIS
        Waits until a VM accepts a PowerShell Direct session.

    .PARAMETER VMName
        Name of the VM.

    .PARAMETER TimeoutMinutes
        How long to wait at most.

    .EXAMPLE
        Wait-LabVMReady -VMName DC01 -TimeoutMinutes 10
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)] [string]$VMName,
        [ValidateRange(1, 60)] [int]$TimeoutMinutes = 10
    )

    $deadline = (Get-Date).AddMinutes($TimeoutMinutes)
    while ($true) {
        try {
            $session = New-LabSession -VMName $VMName
            Remove-PSSession -Session $session
            return
        }
        catch {
            if ((Get-Date) -gt $deadline) {
                throw "$VMName did not accept a PowerShell Direct session within $TimeoutMinutes minutes: $($_.Exception.Message)"
            }
            Start-Sleep -Seconds 10
        }
    }
}

function Restart-LabVM {
    <#
    .SYNOPSIS
        Restarts one or more VMs cleanly and waits until they are back.

    .DESCRIPTION
        Restart-VM -Type Reboot asks Windows inside the VM to restart (like
        Start > Restart), -Wait -For Heartbeat waits until Windows runs again.
        When this Hyper-V module has no -Type parameter, the VM is stopped
        cleanly with Stop-VM and started again instead. Afterwards the script
        waits until PowerShell Direct answers.

    .PARAMETER VMName
        One or more VM names.

    .EXAMPLE
        Restart-LabVM -VMName 'PSBAR-CAFE', 'PSBAR-AFD1'
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)] [string[]]$VMName
    )

    Write-Information "           Restarting $($VMName -join ', ') ..."
    if ((Get-Command -Name Restart-VM).Parameters.ContainsKey('Type')) {
        Restart-VM -Name $VMName -Type Reboot -Force -Wait -For Heartbeat -ErrorAction Stop
    }
    else {
        Stop-VM -Name $VMName -Force -ErrorAction Stop
        Start-VM -Name $VMName -ErrorAction Stop
        Wait-VM -Name $VMName -For Heartbeat -Timeout 900 -ErrorAction Stop
    }
    foreach ($name in $VMName) {
        Wait-LabVMReady -VMName $name
    }
}

function Invoke-LabBaseConfig {
    <#
    .SYNOPSIS
        Runs phase "base configuration" for one VM; returns $true when a restart is needed.

    .PARAMETER VMName
        The lab name of the VM.

    .PARAMETER Phase
        Phase label for the result line.

    .EXAMPLE
        $restartNeeded = Invoke-LabBaseConfig -VMName DC01 -Phase '1 DC01 base configuration'
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory = $true)] [string]$VMName,
        [Parameter(Mandatory = $true)] [string]$Phase
    )

    $session = New-LabSession -VMName $VMName
    try {
        $state = Get-LabVMState -Session $session
        if (Test-LabBaseConfig -State $state -VMName $VMName) {
            Add-LabResult -Phase $Phase -VMName $VMName -Status Skipped -Detail 'name, IP address, gateway, DNS and PowerShell Direct service already correct'
            return $false
        }
        if (-not $PSCmdlet.ShouldProcess($VMName, 'Run Set-PSBarLabHost.ps1')) {
            Add-LabResult -Phase $Phase -VMName $VMName -Status WhatIf -Detail "would run Set-PSBarLabHost.ps1 (now: name $($state.ActiveName), $(@($state.Addresses) -join ', '))"
            return $false
        }
        Copy-LabScript -Session $session
        $null = Invoke-Command -Session $session -ErrorAction Stop -ArgumentList $VMName, $remoteFolder -ScriptBlock {
            param ($name, $folder)
            & (Join-Path -Path $folder -ChildPath 'Set-PSBarLabHost.ps1') -ComputerName $name -NoRestartPrompt
        }
        $after = Get-LabVMState -Session $session
        $restartNeeded = ($after.PendingName -ne $after.ActiveName)
        if ($restartNeeded) { $detail = 'configured, restart needed for the new name' } else { $detail = 'configured' }
        Add-LabResult -Phase $Phase -VMName $VMName -Status Done -Detail $detail
        return $restartNeeded
    }
    finally {
        Remove-PSSession -Session $session
    }
}

# --- Main ------------------------------------------------------------------------
$currentPhase = '0 Preflight'
$currentVM    = '(host)'

# Administrator on the host: needed for the Hyper-V cmdlets.
$identity  = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object -TypeName Security.Principal.WindowsPrincipal -ArgumentList $identity
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'This script must be run as administrator on the Hyper-V host. Start PowerShell with "Run as administrator".'
}
if ($null -eq (Get-Command -Name Get-VM -Module Hyper-V -ErrorAction SilentlyContinue)) {
    throw 'The Hyper-V PowerShell module is not available. Run this script on the Hyper-V host.'
}

# Transcript in lab\logs, also with -WhatIf (it is only a log).
$null = New-Item -Path $logFolder -ItemType Directory -Force -WhatIf:$false
$transcriptPath = Join-Path -Path $logFolder -ChildPath ('Invoke-PSBarLabSetup-{0}.log' -f [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssZ'))
$null = Start-Transcript -Path $transcriptPath -WhatIf:$false

$isWhatIf = [bool]$WhatIfPreference
$failed   = $false
try {
    # --- Phase 0: preflight -------------------------------------------------------
    foreach ($name in $allNames) {
        $currentVM = $name
        try {
            $vm = Get-VM -Name $name -ErrorAction Stop
        }
        catch {
            throw "VM '$name' does not exist in Hyper-V. Create it and install Windows Server first."
        }
        if ($vm.State -eq 'Running') {
            Add-LabResult -Phase $currentPhase -VMName $name -Status Skipped -Detail 'VM is running'
        }
        elseif ($PSCmdlet.ShouldProcess($name, 'Start VM')) {
            Start-VM -Name $name -ErrorAction Stop
            Wait-VM -Name $name -For Heartbeat -Timeout 900 -ErrorAction Stop
            Wait-LabVMReady -VMName $name
            Add-LabResult -Phase $currentPhase -VMName $name -Status Done -Detail 'VM started'
        }
        else {
            Add-LabResult -Phase $currentPhase -VMName $name -Status WhatIf -Detail "VM is $($vm.State); its state cannot be read, the following phases are not simulated"
            throw "WhatIf stops here: $name is not running."
        }
    }

    # --- Phase 0: test both credentials separately ---------------------------------
    # So a wrong password is reported at the start, with the account that is wrong,
    # instead of halfway as "could not connect".
    $currentPhase = '0 Credentials'

    # LocalCredential: on a member VM; the local Administrator stays there,
    # also after the domain join.
    $currentVM = $memberNames[0]
    $localTest = Connect-LabVM -VMName $currentVM -Credential $LocalCredential
    if ($localTest.Outcome -eq 'InvalidCredential') {
        throw "LocalCredential ($($LocalCredential.UserName)) is not accepted by $currentVM. Check the local Administrator password of the VMs."
    }
    if ($localTest.Outcome -eq 'Failed') {
        throw "Could not test LocalCredential on ${currentVM}: $($localTest.Message)"
    }
    Remove-PSSession -Session $localTest.Session
    Add-LabResult -Phase $currentPhase -VMName $currentVM -Status Done -Detail "LocalCredential ($($LocalCredential.UserName)) accepted"

    # DomainCredential: on DC01, but only once DC01 is a domain controller;
    # before that the domain account does not exist yet.
    $currentVM = $dcName
    $domainTest = Connect-LabVM -VMName $dcName -Credential $DomainCredential
    if ($domainTest.Outcome -eq 'Connected') {
        Remove-PSSession -Session $domainTest.Session
        Add-LabResult -Phase $currentPhase -VMName $dcName -Status Done -Detail "DomainCredential ($($DomainCredential.UserName)) accepted"
    }
    elseif ($domainTest.Outcome -eq 'Failed') {
        throw "Could not test DomainCredential on ${dcName}: $($domainTest.Message)"
    }
    else {
        # Rejected: wrong password, or DC01 is not a domain controller yet.
        $dcLocalTest = Connect-LabVM -VMName $dcName -Credential $LocalCredential
        if ($dcLocalTest.Outcome -ne 'Connected') {
            throw ("DC01 accepts neither credential. Either DomainCredential ($($DomainCredential.UserName)) is wrong, " +
                   "or DC01 is not promoted yet and its local Administrator password differs from the one on $($memberNames[0]).")
        }
        try {
            $dcState = Get-LabVMState -Session $dcLocalTest.Session
        }
        finally {
            Remove-PSSession -Session $dcLocalTest.Session
        }
        if ($dcState.DomainRole -ge 4) {
            throw "DomainCredential ($($DomainCredential.UserName)) is not accepted by $dcName, which is already a domain controller. Check the domain administrator password."
        }
        # Not promoted yet: the promotion turns the local Administrator of DC01
        # into the domain administrator, with the same password.
        if (-not (Test-LabSecureStringEqual -First $DomainCredential.Password -Second $LocalCredential.Password)) {
            throw ("DomainCredential has a different password than LocalCredential. DC01 is not promoted yet; the promotion " +
                   'turns its local Administrator into BAR\Administrator with the SAME password. Use that password for DomainCredential.')
        }
        Add-LabResult -Phase $currentPhase -VMName $dcName -Status Skipped -Detail 'DomainCredential cannot be tested before the promotion; its password matches the local Administrator, as needed'
    }

    # --- Phase 1: DC01 base configuration -----------------------------------------
    $currentPhase = '1 DC01 base configuration'
    $currentVM    = $dcName
    if (Invoke-LabBaseConfig -VMName $dcName -Phase $currentPhase) {
        Restart-LabVM -VMName $dcName
    }

    # --- Phase 2: DC01 promotion --------------------------------------------------
    $currentPhase = '2 DC01 promotion'
    $session = New-LabSession -VMName $dcName
    try {
        $state = Get-LabVMState -Session $session
        $isDomainController = ($state.DomainRole -ge 4) -and ($state.Domain -eq $domainName)
        if ($isDomainController) {
            Add-LabResult -Phase $currentPhase -VMName $dcName -Status Skipped -Detail "already a domain controller of $domainName"
            $promote = $false
        }
        elseif (-not $PSCmdlet.ShouldProcess($dcName, "Promote to the first domain controller of $domainName")) {
            Add-LabResult -Phase $currentPhase -VMName $dcName -Status WhatIf -Detail 'would run Install-PSBarLabDomain.ps1 and restart'
            $promote = $false
        }
        else {
            Copy-LabScript -Session $session
            $null = Invoke-Command -Session $session -ErrorAction Stop -ArgumentList $DsrmPassword, $remoteFolder -ScriptBlock {
                param ($dsrm, $folder)
                & (Join-Path -Path $folder -ChildPath 'Install-PSBarLabDomain.ps1') -SafeModeAdministratorPassword $dsrm -NoRebootOnCompletion
            }
            $promote = $true
        }
    }
    finally {
        Remove-PSSession -Session $session
    }
    if ($promote) {
        Restart-LabVM -VMName $dcName
        Add-LabResult -Phase $currentPhase -VMName $dcName -Status Done -Detail "domain controller of $domainName, restarted"
        $isDomainController = $true
    }

    # --- Phase 3: wait for Active Directory ---------------------------------------
    $currentPhase = '3 Wait for Active Directory'
    if (-not $isDomainController) {
        Add-LabResult -Phase $currentPhase -VMName $dcName -Status WhatIf -Detail 'would wait for Get-ADDomain (at most 20 minutes)'
    }
    else {
        $deadline = (Get-Date).AddMinutes(20)
        $adReady  = $false
        while (-not $adReady) {
            try {
                $session = New-LabSession -VMName $dcName
                try {
                    $adReady = [bool](Invoke-Command -Session $session -ErrorAction Stop -ScriptBlock {
                            [bool](Get-ADDomain -ErrorAction Stop)
                        })
                }
                finally {
                    Remove-PSSession -Session $session
                }
            }
            catch {
                $adReady = $false
            }
            if (-not $adReady) {
                if ((Get-Date) -gt $deadline) {
                    throw 'Get-ADDomain did not answer within 20 minutes after the promotion.'
                }
                Start-Sleep -Seconds 15
            }
        }
        Add-LabResult -Phase $currentPhase -VMName $dcName -Status Done -Detail 'Get-ADDomain answers'
    }

    # --- Phase 4: DNS forwarders --------------------------------------------------
    $currentPhase = '4 DNS forwarders'
    if (-not $isDomainController) {
        Add-LabResult -Phase $currentPhase -VMName $dcName -Status WhatIf -Detail "would add forwarders $($dnsForwarders -join ', ')"
    }
    else {
        $session = New-LabSession -VMName $dcName
        try {
            $existing = @(Invoke-Command -Session $session -ErrorAction Stop -ScriptBlock {
                    (Get-DnsServerForwarder -ErrorAction Stop).IPAddress | ForEach-Object { $_.IPAddressToString }
                })
            $missing = @($dnsForwarders | Where-Object { $existing -notcontains $_ })
            if ($missing.Count -eq 0) {
                Add-LabResult -Phase $currentPhase -VMName $dcName -Status Skipped -Detail "forwarders already present: $($existing -join ', ')"
            }
            elseif (-not $PSCmdlet.ShouldProcess($dcName, "Add DNS forwarders $($missing -join ', ')")) {
                Add-LabResult -Phase $currentPhase -VMName $dcName -Status WhatIf -Detail "would add forwarders $($missing -join ', ')"
            }
            else {
                $null = Invoke-Command -Session $session -ErrorAction Stop -ArgumentList (, $missing) -ScriptBlock {
                    param ($addresses)
                    Add-DnsServerForwarder -IPAddress $addresses -ErrorAction Stop
                }
                Add-LabResult -Phase $currentPhase -VMName $dcName -Status Done -Detail "added forwarders $($missing -join ', ')"
            }
        }
        finally {
            Remove-PSSession -Session $session
        }
    }

    # --- Phase 5: AD objects ------------------------------------------------------
    # Like the other phases: first check the state, then only act when needed.
    # Checked: everything Initialize-PSBarLabDirectory.ps1 creates (OUs, groups,
    # accounts, and the group membership of the two test users).
    $currentPhase = '5 AD objects'
    if (-not $isDomainController) {
        Add-LabResult -Phase $currentPhase -VMName $dcName -Status WhatIf -Detail 'would run Initialize-PSBarLabDirectory.ps1 after the promotion'
    }
    else {
        $session = New-LabSession -VMName $dcName
        try {
            $missingObjects = @(Invoke-Command -Session $session -ErrorAction Stop -ScriptBlock {
                    $domainDn = (Get-ADDomain -ErrorAction Stop).DistinguishedName
                    foreach ($ou in 'OU=PSBar', 'OU=Groups,OU=PSBar', 'OU=Users,OU=PSBar', 'OU=ServiceAccounts,OU=PSBar') {
                        try { $null = Get-ADOrganizationalUnit -Identity "$ou,$domainDn" -ErrorAction Stop }
                        catch { "OU $ou" }
                    }
                    foreach ($group in 'PSBar-Tellers', 'PSBar-Managers', 'PSBar-Admins') {
                        try { $null = Get-ADGroup -Identity $group -ErrorAction Stop }
                        catch { "group $group" }
                    }
                    $memberships = @{ 'svc-psbar' = $null; 'test.teller' = 'PSBar-Tellers'; 'test.manager' = 'PSBar-Managers' }
                    foreach ($account in $memberships.Keys) {
                        try {
                            $user = Get-ADUser -Identity $account -Properties MemberOf -ErrorAction Stop
                            $group = $memberships[$account]
                            if ($null -ne $group) {
                                $groupDn = (Get-ADGroup -Identity $group -ErrorAction Stop).DistinguishedName
                                if (@($user.MemberOf) -notcontains $groupDn) { "membership $account in $group" }
                            }
                        }
                        catch { "account $account" }
                    }
                })

            if ($missingObjects.Count -eq 0) {
                Add-LabResult -Phase $currentPhase -VMName $dcName -Status Skipped -Detail 'all OUs, groups, accounts and memberships already exist'
            }
            elseif (-not $PSCmdlet.ShouldProcess($dcName, "Run Initialize-PSBarLabDirectory.ps1 (missing: $($missingObjects -join ', '))")) {
                Add-LabResult -Phase $currentPhase -VMName $dcName -Status WhatIf -Detail "would create: $($missingObjects -join ', ')"
            }
            else {
                Copy-LabScript -Session $session
                $directory = @(Invoke-Command -Session $session -ErrorAction Stop `
                        -ArgumentList $ServiceAccountPassword, $TellerPassword, $ManagerPassword, $remoteFolder -ScriptBlock {
                        param ($svc, $teller, $manager, $folder)
                        & (Join-Path -Path $folder -ChildPath 'Initialize-PSBarLabDirectory.ps1') `
                            -ServiceAccountPassword $svc -TellerPassword $teller -ManagerPassword $manager
                    })
                $created = @($directory | Where-Object { $_.Status -eq 'Created' } | ForEach-Object { $_.Name })
                Add-LabResult -Phase $currentPhase -VMName $dcName -Status Done -Detail "created: $($created -join ', ')"
            }
        }
        finally {
            Remove-PSSession -Session $session
        }
    }

    # --- Phase 6: base configuration of the other VMs, one restart for all ---------
    $currentPhase = '6 Base configuration'
    $toRestart = New-Object -TypeName 'System.Collections.Generic.List[string]'
    foreach ($name in $memberNames) {
        $currentVM = $name
        if (Invoke-LabBaseConfig -VMName $name -Phase $currentPhase) {
            $toRestart.Add($name)
        }
    }
    if ($toRestart.Count -gt 0) {
        $currentVM = $toRestart -join ', '
        Restart-LabVM -VMName $toRestart.ToArray()
    }

    # --- Phase 7: domain join, then restart ---------------------------------------
    $currentPhase = '7 Domain join'
    $toRestart = New-Object -TypeName 'System.Collections.Generic.List[string]'
    foreach ($name in $memberNames) {
        $currentVM = $name
        $session = New-LabSession -VMName $name
        try {
            $state = Get-LabVMState -Session $session
            if ($state.PartOfDomain -and ($state.Domain -eq $domainName)) {
                Add-LabResult -Phase $currentPhase -VMName $name -Status Skipped -Detail "already a member of $domainName"
            }
            elseif (-not $isDomainController) {
                Add-LabResult -Phase $currentPhase -VMName $name -Status WhatIf -Detail "would join $domainName after DC01 is promoted"
            }
            elseif (-not $PSCmdlet.ShouldProcess($name, "Join $domainName")) {
                Add-LabResult -Phase $currentPhase -VMName $name -Status WhatIf -Detail "would run Join-PSBarLabDomain.ps1 and restart"
            }
            else {
                Copy-LabScript -Session $session
                $null = Invoke-Command -Session $session -ErrorAction Stop -ArgumentList $DomainCredential, $remoteFolder -ScriptBlock {
                    param ($credential, $folder)
                    & (Join-Path -Path $folder -ChildPath 'Join-PSBarLabDomain.ps1') -DomainCredential $credential -NoRestartPrompt
                }
                $toRestart.Add($name)
                Add-LabResult -Phase $currentPhase -VMName $name -Status Done -Detail "joined $domainName, restart follows"
            }
        }
        finally {
            Remove-PSSession -Session $session
        }
    }
    if ($toRestart.Count -gt 0) {
        $currentVM = $toRestart -join ', '
        Restart-LabVM -VMName $toRestart.ToArray()
    }

    # --- Phase 8: verification from the host ---------------------------------------
    # A failed check does not stop the other checks; the result follows at the end.
    $currentPhase = '8 Verification'
    $failedChecks = 0
    foreach ($name in $allNames) {
        $currentVM = $name
        try {
            $session = New-LabSession -VMName $name
            try {
                $checks = @(Invoke-Command -Session $session -ErrorAction Stop `
                        -ArgumentList $name, $labAddresses[$name], $domainName -ScriptBlock {
                        param ($expectedName, $expectedAddress, $domain)
                        $computerSystem = Get-CimInstance -ClassName Win32_ComputerSystem
                        $addresses = @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | ForEach-Object { $_.IPAddress })

                        [PSCustomObject]@{ Check = 'Name'; Passed = ($env:COMPUTERNAME -eq $expectedName); Detail = $env:COMPUTERNAME }
                        [PSCustomObject]@{ Check = 'IP address'; Passed = ($addresses -contains $expectedAddress); Detail = ($addresses -join ', ') }
                        $roleText = "domain '$($computerSystem.Domain)', DomainRole $($computerSystem.DomainRole)"
                        [PSCustomObject]@{ Check = 'Domain'; Passed = ($computerSystem.PartOfDomain -and ($computerSystem.Domain -eq $domain)); Detail = $roleText }

                        foreach ($dnsName in @($domain, 'powershellgallery.com')) {
                            try {
                                $answers = @(Resolve-DnsName -Name $dnsName -DnsOnly -ErrorAction Stop |
                                             Where-Object { ($_.Type -eq 'A') -or ($_.Type -eq 'AAAA') } |
                                             ForEach-Object { $_.IPAddress })
                                [PSCustomObject]@{ Check = "DNS $dnsName"; Passed = ($answers.Count -gt 0); Detail = ($answers -join ', ') }
                            }
                            catch {
                                [PSCustomObject]@{ Check = "DNS $dnsName"; Passed = $false; Detail = $_.Exception.Message }
                            }
                        }
                    })
            }
            finally {
                Remove-PSSession -Session $session
            }
        }
        catch {
            $checks = @([PSCustomObject]@{ Check = 'Connection'; Passed = $false; Detail = $_.Exception.Message })
        }

        foreach ($check in $checks) {
            if ($check.Passed) {
                Add-LabResult -Phase $currentPhase -VMName $name -Status Done -Detail "$($check.Check): $($check.Detail)"
            }
            else {
                $failedChecks++
                Add-LabResult -Phase $currentPhase -VMName $name -Status Failed -Detail "$($check.Check): $($check.Detail)"
            }
        }
    }

    if (($failedChecks -gt 0) -and -not $isWhatIf) {
        $failed = $true
        Write-Information ' '
        Write-Information ($script:results | Format-Table -AutoSize -Wrap | Out-String -Width 220)
        throw "Phase 8 (verification): $failedChecks check(s) failed; see the Failed lines in the table above."
    }
}
catch {
    if (-not $failed) {
        $failed = $true
        $message = $_.Exception.Message
        if (-not ($isWhatIf -and ($message -like 'WhatIf stops here*'))) {
            Add-LabResult -Phase $currentPhase -VMName $currentVM -Status Failed -Detail $message
        }
        Write-Information ' '
        Write-Information ($script:results | Format-Table -AutoSize -Wrap | Out-String -Width 220)
        if ($isWhatIf -and ($message -like 'WhatIf stops here*')) {
            return
        }
        throw "Phase $currentPhase failed on ${currentVM}: $message"
    }
    throw
}
finally {
    Write-Information "Transcript: $transcriptPath"
    $null = Stop-Transcript
}

# --- Summary ---------------------------------------------------------------------
Write-Information ' '
Write-Information 'Lab setup finished.'
$script:results
