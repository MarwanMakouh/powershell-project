#Requires -Version 5.1
<#
.SYNOPSIS
    Joins a PSBar lab VM to the domain bar.lab.

.DESCRIPTION
    Run this script on PSBAR-CENTRAL, PSBAR-CAFE and PSBAR-AFD1, after
    Set-PSBarLabHost.ps1 (and its restart) and after DC01 has been promoted:
    locally, or from the Hyper-V host with PowerShell Direct (see
    docs/lab.md). It:

    - refuses to run on DC01 or on a computer without a lab name
    - does nothing if the computer is already a member of bar.lab
    - checks that DC01 is reachable and that bar.lab resolves via DNS, and
      stops with a message that says what is wrong if not
    - joins the computer to bar.lab with -DomainCredential, or asks for a
      domain account with Get-Credential when it is not given
    - restarts, or asks to restart

    No password is stored in this script.

.PARAMETER DomainCredential
    A domain account that may join computers to bar.lab, for example
    BAR\Administrator. When given, the script asks nothing, so it also works
    through Invoke-Command.

.PARAMETER Restart
    What to do after the join, without asking:
      -Restart          restart the computer at the end
      -Restart:$false   do not restart (restart later, for example with
                        Restart-VM from the Hyper-V host)
    Without this parameter the script asks, which only works in an
    interactive session on the VM itself.

.PARAMETER NoRestartPrompt
    Never ask to restart and never restart; only report that a restart is
    needed. For orchestration from the Hyper-V host (Invoke-PSBarLabSetup.ps1),
    which restarts the VM itself with Restart-VM. Takes precedence over
    -Restart.

.EXAMPLE
    .\Join-PSBarLabDomain.ps1

    Checks the prerequisites, asks for a domain account and joins bar.lab.

.EXAMPLE
    .\Join-PSBarLabDomain.ps1 -WhatIf

    Runs all checks and shows what would happen, without joining.

.EXAMPLE
    $domainAdmin = Get-Credential -UserName 'BAR\Administrator' -Message 'Domain administrator'
    .\Join-PSBarLabDomain.ps1 -DomainCredential $domainAdmin -NoRestartPrompt

    Joins bar.lab without any question and without restarting.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [ValidateNotNull()]
    [pscredential]$DomainCredential,

    [switch]$Restart,

    [switch]$NoRestartPrompt
)

# Show progress messages by default, unless the caller chose otherwise.
if (-not $PSBoundParameters.ContainsKey('InformationAction')) {
    $InformationPreference = 'Continue'
}

# Lab plan, see docs/lab.md.
$domainName       = 'bar.lab'
$dcName           = 'DC01'
$dcAddress        = '10.10.10.10'
$allowedComputers = @('PSBAR-CENTRAL', 'PSBAR-CAFE', 'PSBAR-AFD1')

# --- Administrator check ------------------------------------------------------
$identity  = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object -TypeName Security.Principal.WindowsPrincipal -ArgumentList $identity
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'This script must be run as administrator. Start PowerShell with "Run as administrator".'
}

# --- Right machine? ---------------------------------------------------------------
if ($env:COMPUTERNAME -eq $dcName) {
    throw "This script must not run on $dcName. $dcName is the domain controller and is already part of $domainName."
}
if ($allowedComputers -notcontains $env:COMPUTERNAME) {
    throw "This computer is named '$env:COMPUTERNAME', expected one of: $($allowedComputers -join ', '). Run Set-PSBarLabHost.ps1 first and restart."
}

# A rename only becomes active after a restart. Joining in between would join
# the domain with the old name.
$pendingName = (Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\ComputerName\ComputerName' -ErrorAction Stop).ComputerName
if ($pendingName -ne $env:COMPUTERNAME) {
    throw "A rename to '$pendingName' is pending. Restart first, then run this script again."
}

# --- Already a member? --------------------------------------------------------------
try {
    $computerSystem = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
}
catch {
    throw "Could not read the domain membership of this computer: $($_.Exception.Message)"
}

if ($computerSystem.PartOfDomain -and ($computerSystem.Domain -eq $domainName)) {
    Write-Information "[skip]   $env:COMPUTERNAME is already a member of $domainName. Nothing to do."
    return
}
if ($computerSystem.PartOfDomain) {
    throw "$env:COMPUTERNAME is a member of another domain ('$($computerSystem.Domain)'). Remove it from that domain first."
}

# --- Check 1: is DC01 reachable? ---------------------------------------------------
# By IP address, so this test does not depend on DNS. Port 389 (LDAP) is what a
# domain join needs; ping alone can be blocked by a firewall.
Write-Information "Checking whether $dcName ($dcAddress) is reachable on port 389 (LDAP)..."
$dcReachable = Test-NetConnection -ComputerName $dcAddress -Port 389 -InformationLevel Quiet -WarningAction SilentlyContinue
if (-not $dcReachable) {
    throw ("$dcName ($dcAddress) is not reachable on port 389 (LDAP). Check that $dcName is running and promoted, " +
           'that this VM is on the same network, and that its IP address is correct (Set-PSBarLabHost.ps1).')
}
Write-Information "[ok]     $dcName is reachable."

# --- Check 2: does bar.lab resolve via DNS? ------------------------------------------
# Add-Computer finds a domain controller through this SRV record.
$srvName = "_ldap._tcp.dc._msdcs.$domainName"
Write-Information "Checking whether $domainName resolves via DNS ($srvName)..."
try {
    $srvRecords = @(Resolve-DnsName -Name $srvName -Type SRV -DnsOnly -ErrorAction Stop |
                    Where-Object { $_.Type -eq 'SRV' })
}
catch {
    $srvRecords = @()
}

if ($srvRecords.Count -eq 0) {
    $dnsServers = @(Get-DnsClientServerAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
                    Select-Object -ExpandProperty ServerAddresses -Unique)
    if ($dnsServers.Count -eq 0) {
        $dnsServers = @('(none)')
    }
    throw ("$domainName cannot be resolved via DNS: no domain controller found for $srvName. " +
           "Current DNS server(s): $($dnsServers -join ', '). Expected: only $dcAddress ($dcName). " +
           'Run Set-PSBarLabHost.ps1 again, or check the DNS service on DC01.')
}
Write-Information "[ok]     $domainName resolves, domain controller: $($srvRecords[0].NameTarget)."

# --- Join the domain -------------------------------------------------------------
if (-not $PSCmdlet.ShouldProcess($env:COMPUTERNAME, "Join domain $domainName")) {
    return
}

if ($PSBoundParameters.ContainsKey('DomainCredential')) {
    # Given by the caller (for example from the Hyper-V host): no question.
    $credential = $DomainCredential
}
else {
    $credential = Get-Credential -UserName "BAR\Administrator" -Message "Domain account that may join computers to $domainName"
    if ($null -eq $credential) {
        throw 'No credentials given. Nothing was changed.'
    }
}

try {
    Add-Computer -DomainName $domainName -Credential $credential -ErrorAction Stop
}
catch {
    throw "Could not join ${domainName}: $($_.Exception.Message)"
}
Write-Information "[change] $env:COMPUTERNAME joined $domainName."

# --- Restart ------------------------------------------------------------------------
if ($NoRestartPrompt) {
    Write-Information "Restart needed to complete joining $domainName (not restarting: -NoRestartPrompt)."
}
elseif ($PSBoundParameters.ContainsKey('Restart')) {
    # Decided by the caller: no question, so this also works remotely.
    if ($Restart) {
        Write-Information "Restarting $env:COMPUTERNAME to complete joining $domainName."
        Restart-Computer -Force
    }
    else {
        Write-Warning "Restart needed to complete joining $domainName."
    }
}
else {
    $question = "The domain membership becomes active after a restart. Restart $env:COMPUTERNAME now?"
    if ($PSCmdlet.ShouldContinue($question, 'Restart required')) {
        Restart-Computer -Force
    }
    else {
        Write-Warning "Restart later to complete joining $domainName."
    }
}
