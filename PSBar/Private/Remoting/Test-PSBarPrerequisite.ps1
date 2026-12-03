function Test-PSBarPrerequisite {
    <#
    .SYNOPSIS
        Checks whether one or more hosts are ready for a PSBar deployment.

    .DESCRIPTION
        Runs on the central host, before PSBar is deployed to an endpoint.
        Per host it checks:

          1. DNS: the name resolves to an IP address
          2. WinRM: the host answers on WinRM (Test-WSMan)
          3. PowerShell: version 5.1 or newer
          4. rights: the remote session has administrator rights
          5. disk: at least 200 MB free on the system drive
          6. which PSBar version is installed already, if any

        Checks 1 and 2 run on this computer. Checks 3 to 6 run on the hosts
        themselves, with one Invoke-Command for all hosts that passed 1 and 2;
        -ThrottleLimit sets how many hosts are contacted at the same time.

        A host that fails does not stop the others: every host gets its own
        result. A host that fails check 1 or 2 is not contacted any further.

        Returns one object per host (in the order given, duplicates removed)
        with HostName, Ready ($true when there are no problems), PSVersion,
        InstalledVersion ($null when PSBar is not installed) and Problems
        (a list of texts, empty when Ready is $true).

    .PARAMETER ComputerName
        One or more host names, for example PSBAR-CAFE and PSBAR-AFD1. Use
        names, not IP addresses: Kerberos authentication needs the name.

    .PARAMETER Credential
        Account for the remote session. When omitted, the current account is
        used.

    .PARAMETER ThrottleLimit
        Maximum number of hosts contacted at the same time (1-100). Default:
        ThrottleLimit from the configuration, or 5 when there is no
        configuration.

    .EXAMPLE
        Test-PSBarPrerequisite -ComputerName PSBAR-CAFE, PSBAR-AFD1

        Checks both bar locations with the current account.

    .EXAMPLE
        Test-PSBarPrerequisite -ComputerName ((Get-PSBarConfig).Endpoints.HostName) |
            Where-Object { -not $_.Ready } |
            Select-Object HostName, Problems

        Checks every endpoint of the configuration and shows only the hosts
        that are not ready, with their problems.
    #>
    [CmdletBinding()]
    [OutputType('PSBar.PrerequisiteResult')]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string[]]$ComputerName,

        [ValidateNotNull()]
        [pscredential]$Credential,

        [ValidateRange(1, 100)]
        [int]$ThrottleLimit
    )

    $minimumVersion   = [version]'5.1'
    $minimumFreeBytes = 200MB

    if (-not $PSBoundParameters.ContainsKey('ThrottleLimit')) {
        $ThrottleLimit = 5
        try {
            $configured = [int](Get-PSBarConfig -ErrorAction Stop).ThrottleLimit
            if ($configured -ge 1) { $ThrottleLimit = $configured }
        }
        catch {
            Write-Verbose "No PSBar configuration found, using ThrottleLimit $ThrottleLimit."
        }
    }

    # --- One state per host, in the order given -------------------------------------------
    # Case-insensitive: PSBAR-CAFE and psbar-cafe are the same host.
    $hosts = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $state = @{}
    foreach ($name in $ComputerName) {
        $trimmed = $name.Trim()
        if ([string]::IsNullOrEmpty($trimmed) -or $state.ContainsKey($trimmed)) { continue }
        $hosts.Add($trimmed)
        $state[$trimmed] = @{
            Problems         = New-Object -TypeName 'System.Collections.Generic.List[string]'
            PSVersion        = $null
            InstalledVersion = $null
        }
    }

    # --- 1 and 2: DNS and WinRM, from this computer ---------------------------------------
    foreach ($hostName in $hosts) {
        $problems = $state[$hostName].Problems
        try {
            $addresses = @(Resolve-DnsName -Name $hostName -ErrorAction Stop | Where-Object { $_.IPAddress })
            if ($addresses.Count -eq 0) {
                $problems.Add("DNS: '$hostName' resolves, but to no IP address.")
            }
        }
        catch {
            $problems.Add("DNS: '$hostName' cannot be resolved: $($_.Exception.Message)")
        }
        if ($problems.Count -gt 0) { continue }

        try {
            $null = Test-WSMan -ComputerName $hostName -ErrorAction Stop
        }
        catch {
            $problems.Add("WinRM: $hostName does not answer on WinRM (Test-WSMan): $($_.Exception.Message)")
        }
    }

    # --- 3 to 6: on the hosts themselves, all at once ---------------------------------------
    # Kept compatible with old PowerShell versions (no [PSCustomObject], no
    # Get-CimInstance): a host with PowerShell 2.0 must still report its version.
    $remoteCheck = {
        $identity  = [Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = New-Object -TypeName Security.Principal.WindowsPrincipal -ArgumentList $identity
        $isAdmin   = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

        $systemDrive = $env:SystemDrive
        $freeBytes   = $null
        $diskError   = ''
        try {
            $drive     = New-Object -TypeName System.IO.DriveInfo -ArgumentList $systemDrive
            $freeBytes = [long]$drive.AvailableFreeSpace
        }
        catch {
            $diskError = $_.Exception.Message
        }

        $installedVersion = $null
        $psbar = @(Get-Module -ListAvailable -Name PSBar | Sort-Object -Property Version -Descending)
        if ($psbar.Count -gt 0) {
            $installedVersion = $psbar[0].Version.ToString()
        }

        New-Object -TypeName PSObject -Property @{
            PSVersion        = $PSVersionTable.PSVersion.ToString()
            IsAdministrator  = $isAdmin
            UserName         = $identity.Name
            SystemDrive      = $systemDrive
            FreeBytes        = $freeBytes
            DiskError        = $diskError
            InstalledVersion = $installedVersion
        }
    }

    $reachable = @($hosts | Where-Object { $state[$_].Problems.Count -eq 0 })
    if ($reachable.Count -gt 0) {
        # ErrorAction SilentlyContinue instead of Stop, on purpose: with Stop the
        # first host that fails would stop the checks for all other hosts. The
        # errors are collected per host in $remoteErrors instead.
        $remoteErrors = $null
        $invokeParameters = @{
            ComputerName  = $reachable
            ThrottleLimit = $ThrottleLimit
            ScriptBlock   = $remoteCheck
            ErrorAction   = 'SilentlyContinue'
            ErrorVariable = 'remoteErrors'
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $invokeParameters['Credential'] = $Credential
        }

        # Collected one by one: when Invoke-Command stops halfway, the results
        # of the hosts that already answered are kept.
        $remoteResults = New-Object -TypeName 'System.Collections.Generic.List[object]'
        try {
            Invoke-Command @invokeParameters | ForEach-Object { $remoteResults.Add($_) }
        }
        catch {
            # Only an error that stops Invoke-Command as a whole ends up here.
            $remoteErrors = @($remoteErrors) + @($_)
        }

        foreach ($hostName in $reachable) {
            $entry    = $state[$hostName]
            $problems = $entry.Problems
            $result   = $remoteResults | Where-Object { $_.PSComputerName -eq $hostName } | Select-Object -First 1

            if ($null -eq $result) {
                # Find the error of this host: remote errors carry the host in
                # OriginInfo, connection errors in TargetObject or the message.
                $message = 'no answer from the host.'
                foreach ($errorRecord in @($remoteErrors)) {
                    if ($null -eq $errorRecord) { continue }
                    $target = ''
                    if ($errorRecord.PSObject.Properties['OriginInfo'] -and $errorRecord.OriginInfo) {
                        $target = [string]$errorRecord.OriginInfo.PSComputerName
                    }
                    if ([string]::IsNullOrEmpty($target)) {
                        $target = [string]$errorRecord.TargetObject
                    }
                    if (($target -eq $hostName) -or ($errorRecord.Exception.Message -like "*$hostName*") -or ($remoteErrors.Count -eq 1 -and $reachable.Count -eq 1)) {
                        $message = $errorRecord.Exception.Message
                        break
                    }
                }
                $problems.Add("Remoting: the checks could not run on ${hostName}: $message")
                continue
            }

            $entry.PSVersion        = $result.PSVersion
            $entry.InstalledVersion = $result.InstalledVersion

            $version = $result.PSVersion -as [version]
            if ($null -eq $version) {
                $problems.Add("PowerShell: the version on $hostName could not be read ('$($result.PSVersion)').")
            }
            elseif ($version -lt $minimumVersion) {
                $problems.Add("PowerShell: $hostName has version $($result.PSVersion), at least $minimumVersion is needed.")
            }

            if (-not $result.IsAdministrator) {
                $problems.Add("Rights: the session on $hostName (account $($result.UserName)) has no administrator rights.")
            }

            if ($null -eq $result.FreeBytes) {
                $problems.Add("Disk: the free space on $($result.SystemDrive) of $hostName could not be read: $($result.DiskError)")
            }
            elseif ([long]$result.FreeBytes -lt $minimumFreeBytes) {
                $freeMB = [math]::Floor([long]$result.FreeBytes / 1MB)
                $problems.Add("Disk: only $freeMB MB free on $($result.SystemDrive) of $hostName, at least $($minimumFreeBytes / 1MB) MB is needed.")
            }
        }
    }

    # --- Results ------------------------------------------------------------------------
    $readyCount = 0
    foreach ($hostName in $hosts) {
        $entry = $state[$hostName]
        $ready = ($entry.Problems.Count -eq 0)
        if ($ready) {
            $readyCount++
            Write-Verbose "${hostName}: ready."
        }
        else {
            Write-Verbose "${hostName}: not ready. $($entry.Problems -join ' ')"
        }

        [PSCustomObject]@{
            PSTypeName       = 'PSBar.PrerequisiteResult'
            HostName         = $hostName
            Ready            = $ready
            PSVersion        = $entry.PSVersion
            InstalledVersion = $entry.InstalledVersion
            Problems         = $entry.Problems.ToArray()
        }
    }

    Write-PSBarLog -Message "Prerequisite check: $readyCount of $($hosts.Count) host(s) ready." -Level Info
}
