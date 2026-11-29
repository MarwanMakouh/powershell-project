#Requires -Version 5.1
<#
.SYNOPSIS
    Promotes DC01 to the first domain controller of the new forest bar.lab.

.DESCRIPTION
    Run this script on DC01, after Set-PSBarLabHost.ps1 and the restart
    that follows it: locally, or from the Hyper-V host with PowerShell Direct
    (see docs/lab.md). It:

    - checks that it runs as administrator on DC01
    - stops with a clear message if this computer is already a domain
      controller
    - installs the AD-Domain-Services role (skipped if already installed)
    - uses the DSRM password from -SafeModeAdministratorPassword, or asks
      for it twice with Read-Host -AsSecureString when it is not given
    - creates the new forest bar.lab with DNS, after which the server
      restarts automatically (unless -NoRebootOnCompletion is given)

    No password is stored in this script.

.PARAMETER SafeModeAdministratorPassword
    The DSRM password as a SecureString. When given, the script asks
    nothing, so it also works through Invoke-Command. When omitted, the
    password is asked twice on the screen.

.PARAMETER NoRebootOnCompletion
    Do not restart automatically after the promotion. Used from the Hyper-V
    host, which restarts the VM itself with Restart-VM; an automatic restart
    would break the PowerShell Direct session halfway.

.EXAMPLE
    .\Install-PSBarLabDomain.ps1

    Installs AD DS and promotes DC01. Asks for the DSRM password twice.

.EXAMPLE
    .\Install-PSBarLabDomain.ps1 -WhatIf

    Shows what would happen without installing or promoting anything.

.EXAMPLE
    $dsrm = Read-Host -Prompt 'DSRM password' -AsSecureString
    .\Install-PSBarLabDomain.ps1 -SafeModeAdministratorPassword $dsrm -NoRebootOnCompletion

    Promotes DC01 without any question and without restarting.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [ValidateNotNull()]
    [securestring]$SafeModeAdministratorPassword,

    [switch]$NoRebootOnCompletion
)

# Show progress messages by default, unless the caller chose otherwise.
if (-not $PSBoundParameters.ContainsKey('InformationAction')) {
    $InformationPreference = 'Continue'
}

# Lab plan, see docs/lab.md.
$domainName       = 'bar.lab'
$netbiosName      = 'BAR'
$expectedComputer = 'DC01'

function Test-SecureStringEqual {
    <#
    .SYNOPSIS
        Returns $true when two SecureStrings contain the same text.

    .DESCRIPTION
        Used to confirm a password that was typed twice. The plain text only
        exists in memory for the comparison; the unmanaged copies are zeroed
        and freed right after.

    .PARAMETER First
        The first SecureString.

    .PARAMETER Second
        The second SecureString.

    .EXAMPLE
        Test-SecureStringEqual -First $password -Second $confirmation
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory = $true)]
        [Security.SecureString]$First,

        [Parameter(Mandatory = $true)]
        [Security.SecureString]$Second
    )

    $bstrFirst  = [IntPtr]::Zero
    $bstrSecond = [IntPtr]::Zero
    try {
        $bstrFirst  = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($First)
        $bstrSecond = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Second)
        $plainFirst  = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstrFirst)
        $plainSecond = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstrSecond)
        # -ceq: case-sensitive, passwords are case-sensitive.
        return ($plainFirst -ceq $plainSecond)
    }
    finally {
        if ($bstrFirst -ne [IntPtr]::Zero)  { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstrFirst) }
        if ($bstrSecond -ne [IntPtr]::Zero) { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstrSecond) }
    }
}

# --- Administrator check ------------------------------------------------------
$identity  = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object -TypeName Security.Principal.WindowsPrincipal -ArgumentList $identity
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'This script must be run as administrator. Start PowerShell with "Run as administrator".'
}

# --- Right machine? ---------------------------------------------------------------
if ($env:COMPUTERNAME -ne $expectedComputer) {
    throw "This script may only run on $expectedComputer, this computer is '$env:COMPUTERNAME'. Run Set-PSBarLabHost.ps1 -ComputerName $expectedComputer first and restart."
}

# --- Already a domain controller? -------------------------------------------------
try {
    $computerSystem = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
}
catch {
    throw "Could not read the domain role of this computer: $($_.Exception.Message)"
}

# DomainRole: 0/2 = standalone, 1/3 = domain member, 4/5 = domain controller.
if ($computerSystem.DomainRole -ge 4) {
    Write-Warning "$env:COMPUTERNAME is already a domain controller of '$($computerSystem.Domain)'. Nothing to do."
    return
}
if ($computerSystem.PartOfDomain) {
    throw "$env:COMPUTERNAME is a member of domain '$($computerSystem.Domain)'. A new forest needs a standalone server."
}

# --- AD-Domain-Services role ------------------------------------------------------
try {
    $feature = Get-WindowsFeature -Name AD-Domain-Services -ErrorAction Stop
}
catch {
    throw "Could not read the installed roles: $($_.Exception.Message)"
}

if ($feature.Installed) {
    Write-Information '[skip]   Role AD-Domain-Services is already installed.'
}
elseif ($PSCmdlet.ShouldProcess($env:COMPUTERNAME, 'Install role AD-Domain-Services')) {
    try {
        $install = Install-WindowsFeature -Name AD-Domain-Services -IncludeManagementTools -ErrorAction Stop
    }
    catch {
        throw "Could not install AD-Domain-Services: $($_.Exception.Message)"
    }
    if (-not $install.Success) {
        throw 'Installation of AD-Domain-Services did not succeed.'
    }
    Write-Information '[change] Role AD-Domain-Services installed.'
}

# --- Promote to domain controller -------------------------------------------------
if (-not $PSCmdlet.ShouldProcess($domainName, 'Create new forest and promote this server to its first domain controller')) {
    return
}

if ($PSBoundParameters.ContainsKey('SafeModeAdministratorPassword')) {
    # Given by the caller (for example from the Hyper-V host): no question.
    $dsrmPassword = $SafeModeAdministratorPassword
}
else {
    # Ask twice: a typo here would leave a DSRM password nobody knows.
    $dsrmPassword = Read-Host -Prompt 'DSRM password (Directory Services Restore Mode)' -AsSecureString
    $dsrmConfirm  = Read-Host -Prompt 'Confirm DSRM password' -AsSecureString
    if (-not (Test-SecureStringEqual -First $dsrmPassword -Second $dsrmConfirm)) {
        throw 'The DSRM passwords do not match. Nothing was changed, run the script again.'
    }
}

if ($dsrmPassword.Length -eq 0) {
    throw 'The DSRM password cannot be empty.'
}

try {
    Import-Module -Name ADDSDeployment -ErrorAction Stop
}
catch {
    throw "Could not load the ADDSDeployment module: $($_.Exception.Message)"
}

$forestParameters = @{
    DomainName                    = $domainName
    DomainNetbiosName             = $netbiosName
    InstallDns                    = $true
    SafeModeAdministratorPassword = $dsrmPassword
    Force                         = $true  # no extra confirmation, the script is the confirmation
    NoRebootOnCompletion          = [bool]$NoRebootOnCompletion
}

if ($NoRebootOnCompletion) {
    Write-Information "Creating forest $domainName. Restart the server afterwards to complete the promotion."
}
else {
    Write-Information "Creating forest $domainName. The server restarts automatically when done."
}
try {
    Install-ADDSForest @forestParameters -ErrorAction Stop
}
catch {
    throw "Could not create forest ${domainName}: $($_.Exception.Message)"
}
