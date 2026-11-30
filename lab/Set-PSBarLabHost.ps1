#Requires -Version 5.1
<#
.SYNOPSIS
    Applies the base configuration to a PSBar lab VM.

.DESCRIPTION
    Run this script on each lab VM, once, right after the OS installation:
    locally, or from the Hyper-V host with PowerShell Direct (see
    docs/lab.md). Based on the lab plan in docs/lab.md it:

    - renames the computer if the name is not correct yet
    - sets a static IPv4 address with a /24 subnet mask
    - sets the default gateway to 10.10.10.1 (the Hyper-V host with NAT)
    - sets the DNS server to DC01 (10.10.10.10), except on DC01 itself
    - sets the PowerShell Direct service (vmicvmsession) to start
      automatically and starts it
    - enables PowerShell Remoting (WinRM)
    - restarts, or asks to restart, when the computer name was changed

    Changing the IP address breaks a network connection to the VM, but not a
    PowerShell Direct session: that one runs over the Hyper-V VM bus.

    The script is idempotent: settings that are already correct are skipped,
    so it is safe to run it more than once.

.PARAMETER ComputerName
    The lab name of this VM. The IP address is derived from this name.

.PARAMETER InterfaceAlias
    The network adapter to configure. Only needed when the VM has more than
    one active network adapter.

.PARAMETER Restart
    What to do when a restart is needed, without asking:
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
    .\Set-PSBarLabHost.ps1 -ComputerName PSBAR-CAFE

    Configures this VM as PSBAR-CAFE with IP address 10.10.10.31.

.EXAMPLE
    .\Set-PSBarLabHost.ps1 -ComputerName DC01 -InterfaceAlias 'Ethernet 2' -WhatIf

    Shows what would change on DC01, for the adapter 'Ethernet 2', without
    changing anything.

.EXAMPLE
    .\Set-PSBarLabHost.ps1 -ComputerName PSBAR-CAFE -NoRestartPrompt

    Configures the VM without any question and without restarting; used from
    the Hyper-V host, which then restarts the VM with Restart-VM.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter(Mandatory = $true)]
    [ValidateSet('DC01', 'PSBAR-CENTRAL', 'PSBAR-CAFE', 'PSBAR-AFD1')]
    [string]$ComputerName,

    [ValidateNotNullOrEmpty()]
    [string]$InterfaceAlias,

    [switch]$Restart,

    [switch]$NoRestartPrompt
)

# Show progress messages by default, unless the caller chose otherwise
# (for example with -InformationAction SilentlyContinue).
if (-not $PSBoundParameters.ContainsKey('InformationAction')) {
    $InformationPreference = 'Continue'
}

# Lab plan, see docs/lab.md.
$labHosts = @{
    'DC01'          = '10.10.10.10'
    'PSBAR-CENTRAL' = '10.10.10.20'
    'PSBAR-CAFE'    = '10.10.10.31'
    'PSBAR-AFD1'    = '10.10.10.32'
}
$prefixLength   = 24             # 255.255.255.0
$gatewayAddress = '10.10.10.1'   # Hyper-V host with NAT
$dnsAddress     = '10.10.10.10'  # DC01: DNS server for the lab
$ipAddress      = $labHosts[$ComputerName]
$isDc         = ($ComputerName -eq 'DC01')

# --- Administrator check ------------------------------------------------------
$identity  = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object -TypeName Security.Principal.WindowsPrincipal -ArgumentList $identity
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'This script must be run as administrator. Start PowerShell with "Run as administrator".'
}

# --- Select the network adapter -----------------------------------------------
try {
    if ($InterfaceAlias) {
        $adapter = Get-NetAdapter -Name $InterfaceAlias -ErrorAction Stop
    }
    else {
        $adapters = @(Get-NetAdapter -ErrorAction Stop | Where-Object { $_.Status -eq 'Up' })
        if ($adapters.Count -ne 1) {
            throw "Expected exactly one active network adapter, found $($adapters.Count). Use -InterfaceAlias to choose one."
        }
        $adapter = $adapters[0]
    }
}
catch {
    throw "Could not select a network adapter: $($_.Exception.Message)"
}
$ifIndex = $adapter.ifIndex
Write-Information "Configuring '$($adapter.Name)' as $ComputerName ($ipAddress/$prefixLength)."

# --- Computer name --------------------------------------------------------------
# After Rename-Computer the new name only becomes active after a restart. Until
# then it is stored as the pending name in the registry, so we check both.
$pendingName = (Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\ComputerName\ComputerName' -ErrorAction Stop).ComputerName
$restartNeeded = $false

if ($env:COMPUTERNAME -eq $ComputerName) {
    Write-Information "[skip]   Computer name is already $ComputerName."
}
elseif ($pendingName -eq $ComputerName) {
    Write-Information "[skip]   Computer name is already changed to $ComputerName, restart pending."
    $restartNeeded = $true
}
elseif ($PSCmdlet.ShouldProcess($env:COMPUTERNAME, "Rename computer to $ComputerName")) {
    try {
        Rename-Computer -NewName $ComputerName -Force -ErrorAction Stop
        Write-Information "[change] Computer name changed from $env:COMPUTERNAME to $ComputerName."
        $restartNeeded = $true
    }
    catch {
        throw "Could not rename the computer: $($_.Exception.Message)"
    }
}

# --- Static IP address and subnet mask ------------------------------------------
# Correct means: exactly one IPv4 address, the right one, set manually (not DHCP).
$currentIps = @(Get-NetIPAddress -InterfaceIndex $ifIndex -AddressFamily IPv4 -PolicyStore ActiveStore -ErrorAction SilentlyContinue)
$ipIsCorrect = ($currentIps.Count -eq 1) -and
               ($currentIps[0].IPAddress -eq $ipAddress) -and
               ($currentIps[0].PrefixLength -eq $prefixLength) -and
               ($currentIps[0].PrefixOrigin -eq 'Manual')

if ($ipIsCorrect) {
    Write-Information "[skip]   IP address is already $ipAddress/$prefixLength."
}
elseif ($PSCmdlet.ShouldProcess($adapter.Name, "Set static IP address $ipAddress/$prefixLength")) {
    try {
        Set-NetIPInterface -InterfaceIndex $ifIndex -AddressFamily IPv4 -Dhcp Disabled -ErrorAction Stop
        foreach ($oldIp in $currentIps) {
            Remove-NetIPAddress -InterfaceIndex $ifIndex -IPAddress $oldIp.IPAddress -Confirm:$false -ErrorAction Stop
        }
        New-NetIPAddress -InterfaceIndex $ifIndex -AddressFamily IPv4 -IPAddress $ipAddress -PrefixLength $prefixLength -ErrorAction Stop | Out-Null
        Write-Information "[change] IP address set to $ipAddress/$prefixLength."
    }
    catch {
        throw "Could not set the IP address: $($_.Exception.Message)"
    }
}

# --- Default gateway (every VM, DC01 included) ------------------------------------
# Get-NetRoute can return the same route from the active and the persistent
# store, so compare the unique next hops.
$routes   = @(Get-NetRoute -InterfaceIndex $ifIndex -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue)
$nextHops = @($routes | Select-Object -ExpandProperty NextHop -Unique)

if (($nextHops.Count -eq 1) -and ($nextHops[0] -eq $gatewayAddress)) {
    Write-Information "[skip]   Gateway is already $gatewayAddress."
}
elseif ($PSCmdlet.ShouldProcess($adapter.Name, "Set default gateway $gatewayAddress")) {
    try {
        if ($routes.Count -gt 0) {
            Remove-NetRoute -InterfaceIndex $ifIndex -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' -Confirm:$false -ErrorAction Stop
        }
        New-NetRoute -InterfaceIndex $ifIndex -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' -NextHop $gatewayAddress -ErrorAction Stop | Out-Null
        Write-Information "[change] Gateway set to $gatewayAddress."
    }
    catch {
        throw "Could not set the gateway: $($_.Exception.Message)"
    }
}

# --- DNS server ---------------------------------------------------------------------
if ($isDc) {
    Write-Information '[skip]   DNS: on DC01 the DNS client is configured by the DC promotion.'
}
else {
    # @() makes sure a single address is an array; otherwise [0] would return
    # the first character of the string.
    $dnsServers = @((Get-DnsClientServerAddress -InterfaceIndex $ifIndex -AddressFamily IPv4 -ErrorAction Stop).ServerAddresses)

    if (($dnsServers.Count -eq 1) -and ($dnsServers[0] -eq $dnsAddress)) {
        Write-Information "[skip]   DNS server is already $dnsAddress."
    }
    elseif ($PSCmdlet.ShouldProcess($adapter.Name, "Set DNS server $dnsAddress")) {
        try {
            Set-DnsClientServerAddress -InterfaceIndex $ifIndex -ServerAddresses $dnsAddress -ErrorAction Stop
            Write-Information "[change] DNS server set to $dnsAddress."
        }
        catch {
            throw "Could not set the DNS server: $($_.Exception.Message)"
        }
    }
}

# --- PowerShell Direct service (vmicvmsession) -------------------------------------
# By default this service only starts when a PowerShell Direct connection comes
# in. The first connection after a quiet period then fails with
# PSSessionStateBroken while the service is still starting. Started
# automatically, it is already running when the host connects.
$vmSessionService = Get-Service -Name vmicvmsession -ErrorAction SilentlyContinue
if ($null -eq $vmSessionService) {
    Write-Information '[skip]   Service vmicvmsession not found (not a Hyper-V VM, or no integration services).'
}
else {
    if ($vmSessionService.StartType -eq 'Automatic') {
        Write-Information '[skip]   Service vmicvmsession already starts automatically.'
    }
    elseif ($PSCmdlet.ShouldProcess('vmicvmsession', 'Set startup type to Automatic')) {
        try {
            Set-Service -Name vmicvmsession -StartupType Automatic -ErrorAction Stop
            Write-Information '[change] Service vmicvmsession now starts automatically.'
        }
        catch {
            throw "Could not set the startup type of vmicvmsession: $($_.Exception.Message)"
        }
    }

    $vmSessionService.Refresh()
    if ($vmSessionService.Status -eq 'Running') {
        Write-Information '[skip]   Service vmicvmsession is already running.'
    }
    elseif ($PSCmdlet.ShouldProcess('vmicvmsession', 'Start service')) {
        try {
            Start-Service -Name vmicvmsession -ErrorAction Stop
            Write-Information '[change] Service vmicvmsession started.'
        }
        catch {
            throw "Could not start vmicvmsession: $($_.Exception.Message)"
        }
    }
}

# --- PowerShell Remoting (WinRM) ------------------------------------------------------
$winrmService = Get-Service -Name WinRM -ErrorAction Stop
$winrmWorks   = ($winrmService.Status -eq 'Running') -and
                [bool](Test-WSMan -ComputerName localhost -ErrorAction SilentlyContinue)

if ($winrmWorks) {
    Write-Information '[skip]   PowerShell Remoting is already enabled.'
}
elseif ($PSCmdlet.ShouldProcess($ComputerName, 'Enable PowerShell Remoting')) {
    try {
        # -SkipNetworkProfileCheck: before the domain join the network is often
        # 'Public', where Enable-PSRemoting would otherwise refuse.
        Enable-PSRemoting -Force -SkipNetworkProfileCheck -ErrorAction Stop | Out-Null
        Write-Information '[change] PowerShell Remoting enabled.'
    }
    catch {
        throw "Could not enable PowerShell Remoting: $($_.Exception.Message)"
    }
}

# --- Restart ------------------------------------------------------------------------
if (-not $restartNeeded) {
    Write-Information 'Done. No restart needed.'
}
elseif ($WhatIfPreference) {
    Write-Information "What if: a restart would be needed to activate the name $ComputerName."
}
elseif ($NoRestartPrompt) {
    Write-Information "Restart needed to activate the name $ComputerName (not restarting: -NoRestartPrompt)."
}
elseif ($PSBoundParameters.ContainsKey('Restart')) {
    # Decided by the caller: no question, so this also works remotely.
    if ($Restart) {
        Write-Information "Restarting to activate the name $ComputerName."
        Restart-Computer -Force
    }
    else {
        Write-Warning "Restart needed to activate the name $ComputerName, before joining the domain."
    }
}
else {
    $question = "The computer name changes to $ComputerName after a restart. Restart now?"
    if ($PSCmdlet.ShouldContinue($question, 'Restart required')) {
        Restart-Computer -Force
    }
    else {
        Write-Warning "Restart later to activate the name $ComputerName, before joining the domain."
    }
}
