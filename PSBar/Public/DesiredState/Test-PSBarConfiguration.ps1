function Test-PSBarConfiguration {
    <#
    .SYNOPSIS
        Checks whether the bar locations are still as they were installed
        (drift detection).

    .DESCRIPTION
        Runs on the central host and needs the Admin role. It only reads.

        Compares every bar location with its desired state: what the central
        configuration and this module say it must look like. Per host, all
        resources of Private\DesiredState\Resources are checked:

          ModuleVersion         the PSBar version of the central host (Critical)
          Configuration         the generated configuration file (Critical)
          SchemaVersion         the highest migration in the database (Critical)
          ServiceAccountAccess  the service account may use remoting and
                                change the data folder (Critical)
          RoleGroupAccess       the groups of the roles may change the data
                                and log folders (Critical, version 1.4.0)
          MaintenanceTask       exists, enabled, at the right time (Warning)
          EventLogSource        exists (Warning)
          StartMenuShortcut     the shortcut 'PSBar Tellen' to the dashboard
                                is in the start menu (Warning, version 1.4.0)

        The hosts are contacted in parallel, up to -ThrottleLimit. The actual
        state is read on the host (Get); the comparison (Test) happens here.

        Returns PSBar.Drift objects with HostName, Reachable, InDesiredState,
        Resource, Severity, Expected, Actual, Message and CheckedUtc:
          - one object per drift (InDesiredState $false)
          - a host without drift: one object with InDesiredState $true
          - a resource that could not be read, for example because the
            account may not see a task: InDesiredState $null, with the reason
            in Message
          - a host that cannot be reached: one object with Reachable $false,
            not an error

        Repair-PSBarEndpoint corrects the drift.

    .PARAMETER ComputerName
        Bar locations to check. Default: every bar location of
        Get-PSBarEndpointList: Endpoints in the configuration, or the AD
        group EndpointGroup when EndpointSource is 'ADGroup'.

    .PARAMETER Credential
        Account for the remote sessions. When omitted, the current account is
        used.

    .PARAMETER ThrottleLimit
        Maximum number of hosts contacted at the same time (1-100). Default:
        ThrottleLimit from the configuration.

    .PARAMETER Resource
        Only these resources, for example ModuleVersion. Default: all.

    .EXAMPLE
        Test-PSBarConfiguration

        Checks every bar location. A host without drift gives one line with
        InDesiredState True.

    .EXAMPLE
        Test-PSBarConfiguration | Where-Object { $_.InDesiredState -eq $false } | Format-Table HostName, Resource, Severity, Expected, Actual -Wrap

        Shows only the drift, with what was expected and what was found.

    .EXAMPLE
        Test-PSBarConfiguration -ComputerName PSBAR-CAFE -Resource MaintenanceTask, EventLogSource

        Checks two resources on the cafetaria.

    .NOTES
        Role:     Admin.
        Runs on:  The central host.
        Changes:  Nothing, it only reads.

    .LINK
        Repair-PSBarEndpoint

    .LINK
        about_PSBar
    #>
    [CmdletBinding()]
    [OutputType('PSBar.Drift')]
    param (
        [ValidateNotNullOrEmpty()]
        [string[]]$ComputerName,

        [ValidateNotNull()]
        [pscredential]$Credential,

        [ValidateRange(1, 100)]
        [int]$ThrottleLimit,

        [ValidateSet('Configuration', 'EventLogSource', 'MaintenanceTask', 'ModuleVersion', 'SchemaVersion', 'ServiceAccountAccess', 'RoleGroupAccess', 'StartMenuShortcut')]
        [string[]]$Resource
    )

    Assert-PSBarHostRole -HostRole Central -Reason 'The bar locations are compared with their desired state from the central host.'
    Assert-PSBarPermission -Role Admin

    $config = Get-PSBarConfig -ErrorAction Stop
    if (-not $PSBoundParameters.ContainsKey('ComputerName')) {
        $ComputerName = @(Get-PSBarEndpointList -Config $config -ErrorAction Stop | ForEach-Object { $_.HostName })
        if ($ComputerName.Count -eq 0) {
            Write-Warning 'There are no endpoints in the configuration (Endpoints, or the AD group of EndpointGroup), so there is nothing to check.'
            return
        }
    }
    if (-not $PSBoundParameters.ContainsKey('ThrottleLimit')) {
        $ThrottleLimit = [int]$config.ThrottleLimit
        if ($ThrottleLimit -lt 1) { $ThrottleLimit = 5 }
    }

    $driftParameters = @{ HostName = $ComputerName; ThrottleLimit = $ThrottleLimit }
    if ($PSBoundParameters.ContainsKey('Credential')) { $driftParameters['Credential'] = $Credential }
    if ($PSBoundParameters.ContainsKey('Resource')) { $driftParameters['Resource'] = $Resource }
    Get-PSBarDrift @driftParameters
}
