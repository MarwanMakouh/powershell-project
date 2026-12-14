function Repair-PSBarEndpoint {
    <#
    .SYNOPSIS
        Corrects the drift of the bar locations: puts them back in their
        desired state.

    .DESCRIPTION
        Runs on the central host and needs the Admin role.

          1. Get-PSBarDrift finds the drift, as Test-PSBarConfiguration does.
          2. Per host, the Set of every resource that drifted runs, in a
             fixed order:

               ModuleVersion, Configuration, SchemaVersion, EventLogSource,
               ServiceAccountAccess, RoleGroupAccess, MaintenanceTask,
               StartMenuShortcut

             ModuleVersion comes first: the other Sets use the PSBar module
             on the bar location, and SchemaVersion needs its migration
             files. Configuration comes before MaintenanceTask, because the
             time of the task comes from the configuration file. A resource
             that is not in the list comes last.
             A Set with SetRunsOn Host runs on the bar location with
             Invoke-Command; ModuleVersion runs here (Install-PSBar).
          3. The hosts where something was corrected are checked again, and
             every drift gets a result.

        A Set that fails never stops the others: it gets status Failed with
        the error, and the next Set still runs. Every correction is logged.

        Idempotent: a host without drift is left alone and gives no output.
        Running it a second time therefore changes nothing. With -WhatIf it
        shows which Sets would run, and changes nothing.

        Returns one PSBar.RepairResult per drift with HostName, Resource,
        Severity, Status, Expected, Before, After and Message. Status:
          Repaired     the Set ran and the check afterwards is in order
          NotRepaired  the Set ran, but the drift is still there
          Failed       the Set gave an error
          Unreachable  the host could not be reached; nothing was done
        Under -WhatIf, or when a correction is not confirmed, that drift gives
        no result.

        A resource that could not be checked (InDesiredState $null) is not
        corrected: without a known state, a Set would be a guess.

    .PARAMETER ComputerName
        Bar locations to repair. Default: every bar location of
        Get-PSBarEndpointList: Endpoints in the configuration, or the AD
        group EndpointGroup when EndpointSource is 'ADGroup'.

    .PARAMETER Credential
        Account for the remote sessions. When omitted, the current account is
        used. Install-PSBar (ModuleVersion) always uses the current account.

    .PARAMETER ThrottleLimit
        Maximum number of hosts contacted at the same time for the check
        (1-100). Default: ThrottleLimit from the configuration.

    .EXAMPLE
        Repair-PSBarEndpoint -WhatIf

        Shows which corrections would run on which bar location, without
        changing anything.

    .EXAMPLE
        Repair-PSBarEndpoint -ComputerName PSBAR-CAFE | Format-Table HostName, Resource, Status, Before, After -Wrap

        Repairs the cafetaria and shows what was corrected.

    .NOTES
        Role:     Admin, and administrator rights on the bar locations.
        Runs on:  The central host.
        Changes:  On the bar locations, only what drifted: the PSBar module
                  (Install-PSBar), the configuration file (the old one stays
                  as .bak), the database schema, the event source, the
                  rights of the service account and the Maintenance task.

    .LINK
        Test-PSBarConfiguration

    .LINK
        about_PSBar
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType('PSBar.RepairResult')]
    param (
        [ValidateNotNullOrEmpty()]
        [string[]]$ComputerName,

        [ValidateNotNull()]
        [pscredential]$Credential,

        [ValidateRange(1, 100)]
        [int]$ThrottleLimit
    )

    Assert-PSBarHostRole -HostRole Central -Reason 'The bar locations are repaired from the central host.'
    Assert-PSBarPermission -Role Admin

    $config = Get-PSBarConfig -ErrorAction Stop
    if (-not $PSBoundParameters.ContainsKey('ComputerName')) {
        $ComputerName = @(Get-PSBarEndpointList -Config $config -ErrorAction Stop | ForEach-Object { $_.HostName })
        if ($ComputerName.Count -eq 0) {
            Write-Warning 'There are no endpoints in the configuration (Endpoints, or the AD group of EndpointGroup), so there is nothing to repair.'
            return
        }
    }
    if (-not $PSBoundParameters.ContainsKey('ThrottleLimit')) {
        $ThrottleLimit = [int]$config.ThrottleLimit
        if ($ThrottleLimit -lt 1) { $ThrottleLimit = 5 }
    }
    $remoteParameters = @{}
    if ($PSBoundParameters.ContainsKey('Credential')) { $remoteParameters['Credential'] = $Credential }

    $centralConfig = Import-PowerShellDataFile -Path (Resolve-PSBarConfigPath) -ErrorAction Stop
    $endpointList  = @(Get-PSBarEndpointList -Config $centralConfig -ErrorAction Stop)
    $resources = @{}
    foreach ($item in @(Get-PSBarDesiredStateResource -ErrorAction Stop)) { $resources[$item.Name] = $item }
    $order = @('ModuleVersion', 'Configuration', 'SchemaVersion', 'EventLogSource', 'ServiceAccountAccess', 'RoleGroupAccess', 'MaintenanceTask', 'StartMenuShortcut')
    $rank = {
        param ($Name)
        $index = [array]::IndexOf($order, [string]$Name)
        if ($index -lt 0) { $index = $order.Count }
        $index
    }

    # --- 1. The drift --------------------------------------------------------------------------
    $drift = @(Get-PSBarDrift -HostName $ComputerName -ThrottleLimit $ThrottleLimit -CentralConfig $centralConfig @remoteParameters)

    $newResult = {
        param ($Item, $Status, $After, $Message)
        [PSCustomObject]@{
            PSTypeName = 'PSBar.RepairResult'
            HostName   = $Item.HostName
            Resource   = $Item.Resource
            Severity   = $Item.Severity
            Status     = $Status
            Expected   = $Item.Expected
            Before     = $Item.Actual
            After      = $After
            Message    = [string]$Message
        }
    }

    # --- 2. The Sets, per host, in the fixed order ---------------------------------------------------
    $attempted = New-Object -TypeName 'System.Collections.Generic.List[object]'
    $failed    = New-Object -TypeName 'System.Collections.Generic.List[object]'
    foreach ($name in @($drift | ForEach-Object { $_.HostName } | Select-Object -Unique)) {
        $unreachable = @($drift | Where-Object { ($_.HostName -eq $name) -and ($_.Reachable -eq $false) }) | Select-Object -First 1
        if ($null -ne $unreachable) {
            [PSCustomObject]@{
                PSTypeName = 'PSBar.RepairResult'; HostName = $name; Resource = $null; Severity = $null; Status = 'Unreachable'
                Expected = $null; Before = $null; After = $null; Message = $unreachable.Message
            }
            continue
        }

        $hostDrift = @($drift | Where-Object { ($_.HostName -eq $name) -and ($_.InDesiredState -eq $false) } |
                       Sort-Object -Property { & $rank $_.Resource }, Resource)
        if ($hostDrift.Count -eq 0) {
            Write-Verbose "${name}: no drift, nothing to repair."
            continue
        }

        $desired = $null
        try {
            $desired = Get-PSBarDesiredState -HostName $name -CentralConfig $centralConfig -EndpointList $endpointList -ErrorAction Stop
        }
        catch {
            foreach ($item in $hostDrift) { & $newResult $item 'Failed' $item.Actual "The desired state is not known: $($_.Exception.Message)" }
            continue
        }

        foreach ($item in $hostDrift) {
            $resource = $resources[$item.Resource]
            if (-not $PSCmdlet.ShouldProcess($name, "Repair $($item.Resource): '$($item.Actual)' -> '$($item.Expected)'")) { continue }
            try {
                if ($resource.SetRunsOn -eq 'Central') {
                    $null = & $resource.Set $desired
                }
                else {
                    # As text, like every remote scriptblock: it runs without the functions of this module.
                    $set = [scriptblock]::Create($resource.Set.ToString())
                    $null = Invoke-Command -ComputerName $name -ScriptBlock $set -ArgumentList $desired -ErrorAction Stop @remoteParameters
                }
                Write-PSBarLog -Message "Repair-PSBarEndpoint ${name}: ran Set of $($item.Resource)." -Level Info
                $attempted.Add($item)
            }
            catch {
                Write-PSBarLog -Message "Repair-PSBarEndpoint ${name}: Set of $($item.Resource) failed: $($_.Exception.Message)" -Level Error
                $failed.Add((& $newResult $item 'Failed' $item.Actual $_.Exception.Message))
            }
        }
    }

    # --- 3. Check again, and report ------------------------------------------------------------------
    foreach ($result in $failed) { $result }
    if ($attempted.Count -eq 0) { return }

    $hostsAgain = @($attempted | ForEach-Object { $_.HostName } | Select-Object -Unique)
    $after = @(Get-PSBarDrift -HostName $hostsAgain -ThrottleLimit $ThrottleLimit -CentralConfig $centralConfig @remoteParameters -ErrorAction SilentlyContinue)
    foreach ($item in $attempted) {
        $now = @($after | Where-Object { ($_.HostName -eq $item.HostName) -and ($_.Resource -eq $item.Resource) }) | Select-Object -First 1
        $hostNow = @($after | Where-Object { $_.HostName -eq $item.HostName }) | Select-Object -First 1
        if (($null -ne $hostNow) -and ($hostNow.Reachable -eq $false)) {
            & $newResult $item 'NotRepaired' $null "The Set ran, but the host could not be checked again: $($hostNow.Message)"
        }
        elseif ($null -eq $now) {
            & $newResult $item 'Repaired' $item.Expected ''
        }
        elseif ($now.InDesiredState -eq $false) {
            & $newResult $item 'NotRepaired' $now.Actual 'The Set ran, but the drift is still there.'
        }
        else {
            & $newResult $item 'NotRepaired' $now.Actual "The Set ran, but the resource could not be checked again: $($now.Message)"
        }
    }
}
