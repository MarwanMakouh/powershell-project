#Requires -Version 5.1
<#
.SYNOPSIS
    Promotes DC01 to the first domain controller of the new forest bar.lab.

.DESCRIPTION
    Run this script on DC01, after Set-PSBarLabHost.ps1 and the restart
    that follows it: locally, or from the Hyper-V host with PowerShell Direct
    (see docs/lab.md).

    Everything that can be checked is checked BEFORE anything is installed
    or changed:
      1. runs as administrator, on DC01
      2. not a domain controller yet; already a domain controller of bar.lab
         means there is nothing to do
      3. the local Administrator account (it becomes the domain
         administrator): enabled, password required, user may change the
         password. A missing "password required" is repaired; anything else
         stops the script with the fix.
      4. the DSRM password meets the default domain rules: at least 7
         characters and three of the four character types
    Then:
      5. the role AD-Domain-Services is installed (skipped if present)
      6. Test-ADDSForestInstallation runs with the same parameters as the
         promotion; anything but Success stops the script and shows why
      7. Install-ADDSForest creates bar.lab with DNS. When it fails anyway,
         the error lines from C:\Windows\debug\dcpromo.log and event 1168 of
         the Directory Service log are read, and the internal error codes
         are translated to readable text.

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

    Checks everything, installs AD DS and promotes DC01. Asks for the DSRM
    password twice.

.EXAMPLE
    .\Install-PSBarLabDomain.ps1 -WhatIf

    Runs the checks and shows what would happen without changing anything.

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
$dcpromoLog       = Join-Path -Path $env:SystemRoot -ChildPath 'debug\dcpromo.log'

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

function Test-PasswordComplexity {
    <#
    .SYNOPSIS
        Checks a SecureString against the default domain password rules.

    .DESCRIPTION
        The default domain policy demands at least 7 characters and at least
        three of these four character types: uppercase letters, lowercase
        letters, digits, and other characters. Returns the list of problems;
        an empty list means the password is good.

        The plain text only exists in memory for the check; the unmanaged
        copy is zeroed and freed right after. The password itself never
        appears in a message.

    .PARAMETER Password
        The password to check.

    .EXAMPLE
        $problems = @(Test-PasswordComplexity -Password $dsrm)
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [Security.SecureString]$Password
    )

    $bstr = [IntPtr]::Zero
    try {
        $bstr  = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Password)
        $plain = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)

        if ($plain.Length -lt 7) {
            "it has $($plain.Length) character(s), at least 7 are needed"
        }

        # -cmatch: case-sensitive, otherwise [A-Z] would also match 'a'.
        $types = 0
        if ($plain -cmatch '[A-Z]') { $types++ }
        if ($plain -cmatch '[a-z]') { $types++ }
        if ($plain -match '[0-9]') { $types++ }
        if ($plain -match '[^A-Za-z0-9]') { $types++ }
        if ($types -lt 3) {
            "it uses $types of the 4 character types (uppercase, lowercase, digits, other characters), at least 3 are needed"
        }
    }
    finally {
        if ($bstr -ne [IntPtr]::Zero) { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
    }
}

function Get-PromotionErrorDetail {
    <#
    .SYNOPSIS
        Collects the details of a failed promotion as readable text.

    .DESCRIPTION
        Reads the last error lines from dcpromo.log and event 1168 from the
        Directory Service log (since the promotion started), takes the
        internal error codes out of them, and translates every code to text
        with [ComponentModel.Win32Exception], for example
        1327 -> "Account restrictions are preventing this user from signing in."

    .PARAMETER LogPath
        Path of dcpromo.log.

    .PARAMETER Since
        When the promotion started; older events are ignored.

    .EXAMPLE
        Get-PromotionErrorDetail -LogPath $dcpromoLog -Since $promotionStart
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [string]$LogPath,

        [Parameter(Mandatory = $true)]
        [datetime]$Since
    )

    $codes    = New-Object -TypeName 'System.Collections.Generic.List[int]'
    $sections = New-Object -TypeName 'System.Collections.Generic.List[string]'

    # --- dcpromo.log ---
    if (Test-Path -Path $LogPath -PathType Leaf) {
        $errorLines = @(Get-Content -Path $LogPath -Tail 300 -ErrorAction SilentlyContinue |
                        Where-Object { $_ -match '(?i)\berror\b|\bfailed\b' } |
                        Select-Object -Last 8)
        if ($errorLines.Count -gt 0) {
            $sections.Add("Last error lines in ${LogPath}:`n    " + ($errorLines -join "`n    "))
            foreach ($line in $errorLines) {
                foreach ($match in [regex]::Matches($line, '(?i)\berror\b\D{0,20}?(\d{3,5})\b')) {
                    $codes.Add([int]$match.Groups[1].Value)
                }
            }
        }
    }

    # --- Event 1168, Directory Service log ---
    try {
        $events = @(Get-WinEvent -FilterHashtable @{ LogName = 'Directory Service'; Id = 1168; StartTime = $Since } -MaxEvents 3 -ErrorAction Stop)
    }
    catch {
        # No such log yet, or no matching event: nothing to add.
        $events = @()
    }
    foreach ($dsEvent in $events) {
        $firstLines = ($dsEvent.Message -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -First 4) -join ' '
        $sections.Add("Event 1168 (Directory Service) at $($dsEvent.TimeCreated): $firstLines")
        foreach ($match in [regex]::Matches($dsEvent.Message, '(?i)\(decimal\)\D{0,5}(\d+)')) {
            $codes.Add([int]$match.Groups[1].Value)
        }
    }

    # --- Translate the codes ---
    $uniqueCodes = @($codes | Where-Object { $_ -gt 0 } | Sort-Object -Unique)
    if ($uniqueCodes.Count -gt 0) {
        $translated = foreach ($code in $uniqueCodes) {
            $text = (New-Object -TypeName ComponentModel.Win32Exception -ArgumentList $code).Message
            "    $code`: $text"
        }
        $sections.Insert(0, "Error codes found:`n" + ($translated -join "`n"))
    }
    if ($uniqueCodes -contains 1327) {
        $sections.Add(('Hint for 1327 (ERROR_ACCOUNT_RESTRICTION): the local Administrator account becomes the domain ' +
                       'administrator. It must be enabled, require a password, and have a non-empty password that meets ' +
                       "the complexity rules. Set one with: net user Administrator *"))
    }

    if ($sections.Count -eq 0) {
        return "No details found in $LogPath or in the Directory Service log."
    }
    return ($sections -join "`n")
}

# --- 1. Administrator, right machine ----------------------------------------------
$identity  = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object -TypeName Security.Principal.WindowsPrincipal -ArgumentList $identity
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'This script must be run as administrator. Start PowerShell with "Run as administrator".'
}
if ($env:COMPUTERNAME -ne $expectedComputer) {
    throw "This script may only run on $expectedComputer, this computer is '$env:COMPUTERNAME'. Run Set-PSBarLabHost.ps1 -ComputerName $expectedComputer first and restart."
}

# --- 2. Already a domain controller? -----------------------------------------------
try {
    $computerSystem = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
}
catch {
    throw "Could not read the domain role of this computer: $($_.Exception.Message)"
}

# DomainRole: 0/2 = standalone, 1/3 = domain member, 4/5 = domain controller.
if ($computerSystem.DomainRole -ge 4) {
    if ($computerSystem.Domain -eq $domainName) {
        Write-Information "[skip]   $env:COMPUTERNAME is already a domain controller of $domainName. Nothing to do."
        return
    }
    throw "$env:COMPUTERNAME is a domain controller of another domain ('$($computerSystem.Domain)'), not of $domainName."
}
if ($computerSystem.PartOfDomain) {
    throw "$env:COMPUTERNAME is a member of domain '$($computerSystem.Domain)'. A new forest needs a standalone server."
}

# --- 3. Local Administrator account -------------------------------------------------
# In a new forest the built-in local Administrator becomes the domain
# administrator. Find it by its SID (ending in -500): it may have been renamed.
try {
    $administrator = Get-LocalUser -ErrorAction Stop | Where-Object { $_.SID.Value -match '^S-1-5-21-.+-500$' } | Select-Object -First 1
}
catch {
    throw "Could not read the local accounts: $($_.Exception.Message)"
}
if ($null -eq $administrator) {
    throw 'The built-in local Administrator account (SID ending in -500) was not found.'
}
$adminName = $administrator.Name

if (-not $administrator.Enabled) {
    throw ("The local account '$adminName' is disabled. It becomes the domain administrator and must be enabled. " +
           "Fix: Enable-LocalUser -Name '$adminName', then run this script again.")
}
if (-not $administrator.UserMayChangePassword) {
    throw ("The local account '$adminName' may not change its password. The promotion needs that. " +
           "Fix: net user $adminName /passwordchg:yes, then run this script again.")
}
if (-not $administrator.PasswordRequired) {
    if ($PSCmdlet.ShouldProcess($adminName, 'Require a password for the local account (net user /passwordreq:yes)')) {
        $netOutput = & net.exe user $adminName /passwordreq:yes 2>&1
        if ($LASTEXITCODE -ne 0) {
            throw "Could not set 'password required' on '$adminName': $($netOutput -join ' ')"
        }
        Write-Information "[change] The local account '$adminName' now requires a password (it did not, which causes error 1327)."
        Write-Warning "Make sure '$adminName' has a non-empty password that meets the complexity rules (net user $adminName *); otherwise the promotion still fails."
    }
}
else {
    Write-Information "[ok]     Local account '$adminName': enabled, password required, may change its password."
}

# --- 4. DSRM password ----------------------------------------------------------------
$dsrmPassword = $null
if ($PSBoundParameters.ContainsKey('SafeModeAdministratorPassword')) {
    # Given by the caller (for example from the Hyper-V host): no question.
    $dsrmPassword = $SafeModeAdministratorPassword
}
elseif (-not $WhatIfPreference) {
    # Ask twice: a typo here would leave a DSRM password nobody knows.
    $dsrmPassword = Read-Host -Prompt 'DSRM password (Directory Services Restore Mode)' -AsSecureString
    $dsrmConfirm  = Read-Host -Prompt 'Confirm DSRM password' -AsSecureString
    if (-not (Test-SecureStringEqual -First $dsrmPassword -Second $dsrmConfirm)) {
        throw 'The DSRM passwords do not match. Nothing was changed, run the script again.'
    }
}

if ($null -ne $dsrmPassword) {
    $passwordProblems = @(Test-PasswordComplexity -Password $dsrmPassword)
    if ($passwordProblems.Count -gt 0) {
        throw ("The DSRM password does not meet the default domain password rules: " + ($passwordProblems -join '; ') +
               '. Nothing was installed or changed. Choose another password and run the script again.')
    }
    Write-Information '[ok]     DSRM password meets the domain password rules.'
}

# --- 5. AD-Domain-Services role ------------------------------------------------------
try {
    $feature = Get-WindowsFeature -Name AD-Domain-Services -ErrorAction Stop
}
catch {
    throw "Could not read the installed roles: $($_.Exception.Message)"
}

$roleInstalled = $feature.Installed
if ($roleInstalled) {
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
    $roleInstalled = $true
    Write-Information '[change] Role AD-Domain-Services installed.'
}

if (-not $roleInstalled -or ($null -eq $dsrmPassword)) {
    # Only possible with -WhatIf: the test and the promotion need the role and the password.
    Write-Information 'What if: Test-ADDSForestInstallation and Install-ADDSForest would run next.'
    return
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

# --- 6. Test the promotion first ----------------------------------------------------
Write-Information 'Running Test-ADDSForestInstallation (changes nothing)...'
try {
    $testResults = @(Test-ADDSForestInstallation @forestParameters -ErrorAction Stop -WarningAction SilentlyContinue)
}
catch {
    throw "Test-ADDSForestInstallation could not run: $($_.Exception.Message)"
}
$failedTests = @($testResults | Where-Object { [string]$_.Status -ne 'Success' })
if ($failedTests.Count -gt 0) {
    $messages = $failedTests | ForEach-Object { "    [$($_.Status)] $($_.Message)" }
    throw ("The prerequisite check for the new forest did not succeed, so the promotion was not started:`n" + ($messages -join "`n"))
}
Write-Information '[ok]     Test-ADDSForestInstallation: Success.'

# --- 7. Promote ----------------------------------------------------------------------
if (-not $PSCmdlet.ShouldProcess($domainName, 'Create new forest and promote this server to its first domain controller')) {
    return
}

if ($NoRebootOnCompletion) {
    Write-Information "Creating forest $domainName. Restart the server afterwards to complete the promotion."
}
else {
    Write-Information "Creating forest $domainName. The server restarts automatically when done."
}

$promotionStart = Get-Date
$failure = $null
try {
    $promotion = @(Install-ADDSForest @forestParameters -ErrorAction Stop -WarningAction SilentlyContinue)
    # Install-ADDSForest can also report a failure in its result instead of throwing.
    $failedResults = @($promotion | Where-Object { ($null -ne $_.Status) -and ([string]$_.Status -ne 'Success') })
    if ($failedResults.Count -gt 0) {
        $failure = ($failedResults | ForEach-Object { "[$($_.Status)] $($_.Message)" }) -join ' '
    }
}
catch {
    $failure = $_.Exception.Message
}

if ($null -ne $failure) {
    $details = Get-PromotionErrorDetail -LogPath $dcpromoLog -Since $promotionStart
    throw "Could not create forest ${domainName}: $failure`n$details"
}
Write-Information "[change] Forest $domainName created."
