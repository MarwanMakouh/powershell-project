function Get-PSBarDrift {
    <#
    .SYNOPSIS
        Compares the bar locations with their desired state, resource by
        resource.

    .DESCRIPTION
        The engine of drift detection, shared by Test-PSBarConfiguration,
        Repair-PSBarEndpoint, Test-PSBarEndpoint and the nightly run. It has
        no role check of its own: the public commands do that. It only reads.

          1. Get-PSBarDesiredState for every host, on the central host. A
             host without a desired state (not in Endpoints, never
             installed) gets an error and is skipped.
          2. One Invoke-Command for all hosts, in parallel up to
             -ThrottleLimit, that runs the Get of every resource on the host.
             The resources and the desired states go as one XML text
             (PSSerializer, depth 4), and every actual state comes back the
             same way: remoting would turn deeper levels into text. Each host
             picks its own desired state by its computer name.
          3. On the central host, per host and resource: Test compares the
             desired and the actual state, Report describes both. A Get that
             failed, or that says it cannot read the state (Unknown), is
             reported as unknown, not as drift.

        Returns PSBar.Drift objects with HostName, Reachable, InDesiredState,
        Resource, Severity, Expected, Actual, Message and CheckedUtc:
          - one per resource that drifted: InDesiredState $false
          - one per resource that could not be checked: InDesiredState $null
            and the reason in Message
          - one per host without drift and without unknown resources:
            InDesiredState $true, Resource empty
          - one per host that cannot be reached: Reachable $false, the reason
            in Message, no error

    .PARAMETER HostName
        The bar locations, as HostName in Endpoints.

    .PARAMETER Credential
        Account for the remote sessions. When omitted, the current account is
        used.

    .PARAMETER ThrottleLimit
        Maximum number of hosts contacted at the same time (1-100). Default: 5.

    .PARAMETER Resource
        Only these resources. Default: all.

    .PARAMETER CentralConfig
        The central configuration as read from the file. Default: read it.

    .EXAMPLE
        Get-PSBarDrift -HostName PSBAR-CAFE, PSBAR-AFD1 -ThrottleLimit 5

        Compares both bar locations with their desired state.
    #>
    [CmdletBinding()]
    [OutputType('PSBar.Drift')]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string[]]$HostName,

        [ValidateNotNull()]
        [pscredential]$Credential,

        [ValidateRange(1, 100)]
        [int]$ThrottleLimit = 5,

        [ValidateNotNullOrEmpty()]
        [string[]]$Resource,

        [ValidateNotNull()]
        [hashtable]$CentralConfig
    )

    if (-not $PSBoundParameters.ContainsKey('CentralConfig')) {
        $CentralConfig = Import-PowerShellDataFile -Path (Resolve-PSBarConfigPath) -ErrorAction Stop
    }
    $resourceParameters = @{}
    if ($PSBoundParameters.ContainsKey('Resource')) { $resourceParameters['Name'] = $Resource }
    $resources = @(Get-PSBarDesiredStateResource @resourceParameters -ErrorAction Stop)
    $culture   = [Globalization.CultureInfo]::InvariantCulture
    $checkedUtc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', $culture)

    $newDrift = {
        param ($Computer, $Reachable, $InDesiredState, $Item, $Report, $Message)
        $expected = $null
        $found    = $null
        if ($null -ne $Report) { $expected = [string]$Report.Expected; $found = [string]$Report.Actual }
        $resourceName = $null
        $severity     = $null
        if ($null -ne $Item) { $resourceName = [string]$Item.Name; $severity = [string]$Item.Severity }
        [PSCustomObject]@{
            PSTypeName     = 'PSBar.Drift'
            HostName       = $Computer
            Reachable      = $Reachable
            InDesiredState = $InDesiredState
            Resource       = $resourceName
            Severity       = $severity
            Expected       = $expected
            Actual         = $found
            Message        = [string]$Message
            CheckedUtc     = $checkedUtc
        }
    }

    # --- 1. The desired state of every host, on the central host ------------------------------
    $hosts = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $desiredByHost = @{}
    # Once for all hosts: with an AD group, that is one search.
    $endpointList = @(Get-PSBarEndpointList -Config $CentralConfig -ErrorAction Stop)
    foreach ($name in $HostName) {
        if ($desiredByHost.ContainsKey($name)) { continue }
        try {
            $desiredByHost[$name] = Get-PSBarDesiredState -HostName $name -CentralConfig $CentralConfig -EndpointList $endpointList -ErrorAction Stop
            $hosts.Add($name)
        }
        catch {
            Write-Error -Message "The desired state of $name is not known, so it was not checked: $($_.Exception.Message)" -TargetObject $name -Category ObjectNotFound
        }
    }
    if ($hosts.Count -eq 0) { return }

    # --- 2. Get of every resource, on every host at once -------------------------------------------
    $plan = [System.Management.Automation.PSSerializer]::Serialize(@{
            Resources     = @($resources | ForEach-Object { @{ Name = $_.Name; Get = $_.Get.ToString() } })
            DesiredByHost = $desiredByHost
        }, 4)
    $remoteGet = {
        param ($PlanXml)
        $plan = [System.Management.Automation.PSSerializer]::Deserialize($PlanXml)
        $desired = $null
        foreach ($key in @($plan.DesiredByHost.Keys)) {
            if (([string]$key).Split('.')[0] -eq $env:COMPUTERNAME) { $desired = $plan.DesiredByHost[$key] }
        }
        if ($null -eq $desired) {
            return (New-Object -TypeName PSObject -Property @{ Resource = ''; ActualXml = ''; Error = "No desired state was sent for $env:COMPUTERNAME." })
        }
        foreach ($item in @($plan.Resources)) {
            try {
                $get = [scriptblock]::Create([string]$item.Get)
                $actual = @(& $get $desired) | Select-Object -First 1
                New-Object -TypeName PSObject -Property @{
                    Resource  = [string]$item.Name
                    ActualXml = [System.Management.Automation.PSSerializer]::Serialize($actual, 3)
                    Error     = ''
                }
            }
            catch {
                New-Object -TypeName PSObject -Property @{ Resource = [string]$item.Name; ActualXml = ''; Error = $_.Exception.Message }
            }
        }
    }

    # SilentlyContinue on purpose: one host that cannot be reached must not
    # stop the check of the others. Errors are matched per host.
    $invokeParameters = @{
        ComputerName  = $hosts.ToArray()
        ThrottleLimit = $ThrottleLimit
        ScriptBlock   = $remoteGet
        ArgumentList  = $plan
        ErrorAction   = 'SilentlyContinue'
        ErrorVariable = 'remoteErrors'
    }
    if ($PSBoundParameters.ContainsKey('Credential')) { $invokeParameters['Credential'] = $Credential }
    $remoteErrors = $null
    $answers = New-Object -TypeName 'System.Collections.Generic.List[object]'
    try {
        Invoke-Command @invokeParameters | ForEach-Object { $answers.Add($_) }
    }
    catch {
        $remoteErrors = @($remoteErrors) + @($_)
    }

    # --- 3. Test and Report, on the central host -----------------------------------------------
    foreach ($name in $hosts) {
        $hostAnswers = @($answers | Where-Object { $_.PSComputerName -eq $name })
        if ($hostAnswers.Count -eq 0) {
            $reason = Get-PSBarRemoteErrorMessage -ErrorRecord @($remoteErrors) -HostName $name -HostCount $hosts.Count
            Write-PSBarLog -Message "Drift ${name}: unreachable. $reason" -Level Warning
            & $newDrift $name $false $null $null $null "Unreachable: $reason"
            continue
        }
        $hostError = @($hostAnswers | Where-Object { [string]::IsNullOrEmpty([string]$_.Resource) -and $_.Error }) | Select-Object -First 1
        if ($null -ne $hostError) {
            Write-PSBarLog -Message "Drift ${name}: not checked. $($hostError.Error)" -Level Warning
            & $newDrift $name $true $null $null $null $hostError.Error
            continue
        }

        $desired = $desiredByHost[$name]
        $drifted = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $unknown = 0
        foreach ($item in $resources) {
            $answer = $hostAnswers | Where-Object { $_.Resource -eq $item.Name } | Select-Object -First 1
            $actual = $null
            $reason = ''
            $inDesiredState = $false
            if ($null -eq $answer) {
                $reason = "No answer for $($item.Name)."
            }
            elseif ($answer.Error) {
                $reason = "Get failed: $($answer.Error)"
            }
            else {
                if ($answer.ActualXml) { $actual = [System.Management.Automation.PSSerializer]::Deserialize([string]$answer.ActualXml) }
                if (($null -ne $actual) -and $actual.PSObject.Properties['Unknown'] -and $actual.Unknown) { $reason = [string]$actual.Unknown }
            }

            $report = $null
            try { $report = & $item.Report $desired $actual } catch { $report = @{ Expected = ''; Actual = "the report failed: $($_.Exception.Message)" } }

            if (-not $reason) {
                try {
                    $inDesiredState = [bool](@(& $item.Test $desired $actual) | Select-Object -Last 1)
                }
                catch {
                    $reason = "Test failed: $($_.Exception.Message)"
                }
            }
            if ($reason) {
                $unknown++
                & $newDrift $name $true $null $item $report $reason
                continue
            }
            if (-not $inDesiredState) {
                $drifted.Add("$($item.Name) ($($item.Severity))")
                & $newDrift $name $true $false $item $report ''
            }
        }

        if (($drifted.Count -eq 0) -and ($unknown -eq 0)) {
            Write-PSBarLog -Message "Drift ${name}: in the desired state." -Level Info
            & $newDrift $name $true $true $null $null ''
        }
        else {
            $level = 'Info'
            if ($drifted.Count -gt 0) { $level = 'Warning' }
            Write-PSBarLog -Message "Drift ${name}: $($drifted.Count) drift(s) [$($drifted -join ', ')], $unknown resource(s) not checked." -Level $level
        }
    }
}
