#Requires -Version 5.1
<#
.SYNOPSIS
    Checks whether the PSBar lab is ready: DNS, WinRM, remoting, domain
    membership and the AD objects.

.DESCRIPTION
    Run this script on PSBAR-CENTRAL, logged on with a domain account that is
    an administrator on the lab machines (for example BAR\Administrator).

    For PSBAR-CAFE and PSBAR-AFD1 it checks:
    - DNS resolution of the name
    - WinRM reachability with Test-WSMan
    - whether Invoke-Command works, and which PowerShell version runs there
    - whether the machine is a member of bar.lab

    On DC01 it checks whether the groups PSBar-Tellers, PSBar-Managers and
    PSBar-Admins and the account svc-psbar exist.

    Every check returns one object with Host, Controle, Resultaat (Geslaagd
    or Mislukt) and Detail. A failed check does not stop the script; all other
    checks still run. At the end a summary shows how many checks passed and
    failed.

    The output is in Dutch, because the report is meant for the lab
    documentation.

.EXAMPLE
    .\Test-PSBarLab.ps1

    Runs all checks and shows the results as a table, followed by the summary.

.EXAMPLE
    .\Test-PSBarLab.ps1 | Where-Object Resultaat -eq 'Mislukt' | Format-List

    Shows only the failed checks, with the full detail.

.EXAMPLE
    Invoke-Command -VMName PSBAR-CENTRAL -Credential $domainAdmin -ScriptBlock {
        param ($cred) & C:\PSBarLab\Test-PSBarLab.ps1 -Credential $cred
    } -ArgumentList $domainAdmin

    From the Hyper-V host with PowerShell Direct. -Credential is needed
    there: see the help of that parameter.

.PARAMETER Credential
    Domain account used for Invoke-Command to the lab machines. Without it,
    the account of the current session is used.

    Needed when the script itself runs in a remote session (for example
    PowerShell Direct from the Hyper-V host): that session may not pass its
    own credentials on to a third machine (the Kerberos "second hop"), so
    the account must be given explicitly.
#>
[CmdletBinding()]
param (
    [ValidateNotNull()]
    [pscredential]$Credential
)

# Show the summary by default, unless the caller chose otherwise.
if (-not $PSBoundParameters.ContainsKey('InformationAction')) {
    $InformationPreference = 'Continue'
}

# Lab plan, see docs/lab.md.
$domainName = 'bar.lab'
$dcName     = 'DC01'
$endpoints  = [ordered]@{
    'PSBAR-CAFE' = '10.10.10.31'
    'PSBAR-AFD1' = '10.10.10.32'
}
$adPlan = @(
    @{ Name = 'PSBar-Tellers';  Kind = 'Group' }
    @{ Name = 'PSBar-Managers'; Kind = 'Group' }
    @{ Name = 'PSBar-Admins';   Kind = 'Group' }
    @{ Name = 'svc-psbar';      Kind = 'User' }
)

# Do not wait the default 3 minutes for a machine that is down.
$sessionOption = New-PSSessionOption -OpenTimeout 15000 -OperationTimeout 30000

# Common parameters for every Invoke-Command: with -Credential the given
# account is used, otherwise the account of this session.
$remoteParameters = @{ SessionOption = $sessionOption; ErrorAction = 'Stop' }
if ($PSBoundParameters.ContainsKey('Credential')) {
    $remoteParameters.Credential = $Credential
}

function Invoke-LabCheck {
    <#
    .SYNOPSIS
        Runs one check and always returns one result object.

    .DESCRIPTION
        The test script block returns a detail text when the check passes and
        throws an error when it fails. Every error is caught here and turned
        into a result with Resultaat 'Mislukt', so one failed check never
        stops the other checks.

    .PARAMETER HostName
        The machine the check is about.

    .PARAMETER Check
        Short name of the check.

    .PARAMETER Test
        Script block that returns a detail text, or throws on failure.

    .EXAMPLE
        Invoke-LabCheck -HostName 'PSBAR-CAFE' -Check 'WinRM' -Test { Test-WSMan -ComputerName 'PSBAR-CAFE' -ErrorAction Stop | Out-Null; 'OK' }
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$HostName,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Check,

        [Parameter(Mandatory = $true)]
        [scriptblock]$Test
    )

    # Inside a check every error counts as a failure, also non-terminating ones.
    $ErrorActionPreference = 'Stop'
    try {
        $detail    = (& $Test) -join '; '
        $resultaat = 'Geslaagd'
    }
    catch {
        $detail    = $_.Exception.Message
        $resultaat = 'Mislukt'
    }

    [PSCustomObject]@{
        Host      = $HostName
        Controle  = $Check
        Resultaat = $resultaat
        Detail    = $detail
    }
}

# --- Context warnings (do not stop the script) ---------------------------------
if ($env:COMPUTERNAME -ne 'PSBAR-CENTRAL') {
    Write-Warning "This script is meant to run on PSBAR-CENTRAL, this is $env:COMPUTERNAME."
}
if (($env:USERDOMAIN -ne 'BAR') -and -not $PSBoundParameters.ContainsKey('Credential')) {
    Write-Warning "You are logged on as $env:USERDOMAIN\$env:USERNAME. Remoting in the domain needs a domain account."
}

# --- All checks -------------------------------------------------------------------
$allChecks = {
    foreach ($computer in $endpoints.Keys) {
        $fqdn       = "$computer.$domainName"
        $expectedIp = $endpoints[$computer]

        Invoke-LabCheck -HostName $computer -Check 'DNS-resolutie' -Test {
            $addresses = @(Resolve-DnsName -Name $fqdn -Type A -DnsOnly |
                           Where-Object { $_.Type -eq 'A' } |
                           Select-Object -ExpandProperty IPAddress)
            if ($addresses.Count -eq 0) {
                throw "Geen A-record gevonden voor $fqdn."
            }
            if ($addresses -notcontains $expectedIp) {
                throw "$fqdn wijst naar $($addresses -join ', '), verwacht $expectedIp."
            }
            "$fqdn -> $($addresses -join ', ')"
        }

        Invoke-LabCheck -HostName $computer -Check 'WinRM (Test-WSMan)' -Test {
            $wsman = Test-WSMan -ComputerName $computer
            "WinRM antwoordt ($($wsman.ProductVersion))"
        }

        # One remote call for both the version and the domain membership.
        $remote      = $null
        $remoteError = $null
        try {
            $remote = Invoke-Command -ComputerName $computer @remoteParameters -ScriptBlock {
                $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
                [PSCustomObject]@{
                    PSVersion    = $PSVersionTable.PSVersion.ToString()
                    PartOfDomain = $cs.PartOfDomain
                    Domain       = $cs.Domain
                }
            }
        }
        catch {
            $remoteError = $_.Exception.Message
        }

        Invoke-LabCheck -HostName $computer -Check 'Invoke-Command' -Test {
            if ($remoteError) {
                throw $remoteError
            }
            "Gelukt, PowerShell $($remote.PSVersion)"
        }

        Invoke-LabCheck -HostName $computer -Check 'Domeinlidmaatschap' -Test {
            if ($remoteError) {
                throw 'Niet te controleren: Invoke-Command is mislukt.'
            }
            if (-not ($remote.PartOfDomain -and ($remote.Domain -eq $domainName))) {
                throw "Geen lid van $domainName (domein/werkgroep: $($remote.Domain))."
            }
            "Lid van $domainName"
        }
    }

    # --- AD objects, checked on DC01 itself ---
    $adResults = @()
    $adError   = $null
    try {
        $adResults = @(Invoke-Command -ComputerName $dcName @remoteParameters -ArgumentList (, $adPlan) -ScriptBlock {
            param ([object[]]$Plan)
            Import-Module -Name ActiveDirectory -ErrorAction Stop
            foreach ($item in $Plan) {
                try {
                    if ($item.Kind -eq 'Group') {
                        $adObject = Get-ADGroup -Identity $item.Name -ErrorAction Stop
                    }
                    else {
                        $adObject = Get-ADUser -Identity $item.Name -ErrorAction Stop
                    }
                    [PSCustomObject]@{ Name = $item.Name; Exists = $true; Detail = $adObject.DistinguishedName }
                }
                catch {
                    [PSCustomObject]@{ Name = $item.Name; Exists = $false; Detail = $_.Exception.Message }
                }
            }
        })
    }
    catch {
        $adError = $_.Exception.Message
    }

    foreach ($item in $adPlan) {
        if ($item.Kind -eq 'Group') { $label = "AD-groep $($item.Name)" } else { $label = "AD-account $($item.Name)" }

        Invoke-LabCheck -HostName $dcName -Check $label -Test {
            if ($adError) {
                throw "Niet te controleren via ${dcName}: $adError"
            }
            $found = $adResults | Where-Object { $_.Name -eq $item.Name } | Select-Object -First 1
            if (-not $found) {
                throw "Geen antwoord ontvangen voor $($item.Name)."
            }
            if (-not $found.Exists) {
                throw "Bestaat niet: $($found.Detail)"
            }
            $found.Detail
        }
    }
}

# Tee-Object passes each result on immediately and also keeps it for the summary.
& $allChecks | Tee-Object -Variable results

# --- Summary --------------------------------------------------------------------
$passed = @($results | Where-Object { $_.Resultaat -eq 'Geslaagd' }).Count
$failed = @($results | Where-Object { $_.Resultaat -eq 'Mislukt' }).Count

Write-Information "Samenvatting: $passed geslaagd, $failed mislukt (van $($passed + $failed) controles)."
if ($failed -gt 0) {
    Write-Warning "$failed controle(s) mislukt. Bekijk de details met: .\Test-PSBarLab.ps1 | Where-Object Resultaat -eq 'Mislukt' | Format-List"
}
