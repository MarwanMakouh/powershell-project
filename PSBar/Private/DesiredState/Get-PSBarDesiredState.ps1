function Get-PSBarDesiredState {
    <#
    .SYNOPSIS
        Describes how one bar location must look, from the central
        configuration and the module manifest.

    .DESCRIPTION
        Runs on the central host. Reads nothing on the bar location itself:
        the desired state only depends on what the central host knows, so it
        is the same every time and for every check. It changes nothing
        either: the LocationId comes from the Location row that Install-PSBar
        made for the host in the central database. A host without that row
        was never installed, and has no desired state yet.

        Returns one PSBar.DesiredState object with:

          HostName, LocationName
                              the bar location, from Get-PSBarEndpointList
          LocationId          the Id of its Location row in the central
                              database
          ModuleVersion       the version in PSBar.psd1 of this module
          SchemaVersion       the highest migration NNN_name.sql in
                              Data\schema of this module
          ConfigurationText   the configuration file as Install-PSBar writes
                              it (Get-PSBarEndpointConfig and
                              ConvertTo-PSBarEndpointConfigText)
          ConfigurationHash   its SHA256 hash, without the comment lines
                              (Get-PSBarConfigurationHash)
          DataPath, LogPath   as in the configuration, with %NAME% not yet
                              expanded: the bar location expands them itself
          EventLogSource      the event source of the configuration
          ServiceAccount      the service account, or empty when there is none
          TaskPath, TaskName, TaskTime
                              the Maintenance task (Get-PSBarTaskDefinition),
                              daily one hour after ScheduleTime
          RoleGroups          the AD groups of Roles (Teller, Manager and
                              Admin), which need Modify on DataPath and
                              LogPath (version 1.4.0)
          ShortcutName, ShortcutProgram, ShortcutArguments
                              the start menu shortcut to the dashboard
                              (Get-PSBarShortcutDefinition, version 1.4.0)

        The resources in Private\DesiredState\Resources compare this with the
        actual state on the bar location.

    .PARAMETER HostName
        The bar location, as HostName in Endpoints of the central
        configuration.

    .PARAMETER CentralConfig
        The central configuration as read from the file (not from the cache:
        the cache has %NAME% in the paths expanded for the central host).
        Default: Import-PowerShellDataFile of the configuration file.

    .PARAMETER EndpointList
        The bar locations, from Get-PSBarEndpointList. Default: ask it, with
        the central configuration. A caller that needs the desired state of
        several hosts passes the list once, so an AD group is searched only
        once.

    .EXAMPLE
        Get-PSBarDesiredState -HostName PSBAR-CAFE

        Shows how the cafetaria must look.

    .EXAMPLE
        (Get-PSBarDesiredState -HostName PSBAR-AFD1).ConfigurationHash

        Shows the hash that the configuration file of PSBAR-AFD1 must have.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$HostName,

        [ValidateNotNull()]
        [hashtable]$CentralConfig,

        [AllowEmptyCollection()]
        [object[]]$EndpointList
    )

    if (-not $PSBoundParameters.ContainsKey('CentralConfig')) {
        $CentralConfig = Import-PowerShellDataFile -Path (Resolve-PSBarConfigPath) -ErrorAction Stop
    }

    if (-not $PSBoundParameters.ContainsKey('EndpointList')) {
        $EndpointList = @(Get-PSBarEndpointList -Config $CentralConfig -ErrorAction Stop)
    }
    $endpoint = @($EndpointList | Where-Object { [string]$_.HostName -eq $HostName }) | Select-Object -First 1
    if ($null -eq $endpoint) {
        throw "'$HostName' is not in Endpoints of the central configuration (or in the AD group of EndpointGroup), so its desired state is not known."
    }

    # --- The location: the row that Install-PSBar made, read only ----------------------------
    $locationId = [string](Invoke-PSBarQuery -As Scalar -ErrorAction Stop -SqlParameters @{ HostName = [string]$endpoint.HostName } `
            -Query 'SELECT Id FROM Location WHERE HostName = @HostName COLLATE NOCASE;')
    if ([string]::IsNullOrEmpty($locationId)) {
        throw "$HostName has no Location row in the central database: it was never installed. Run Install-PSBar -ComputerName $HostName first."
    }

    # --- The module: version and highest migration -----------------------------------------
    $moduleRoot = $script:PSBarModuleRoot
    $moduleVersion = [string](Import-PowerShellDataFile -Path (Join-Path -Path $moduleRoot -ChildPath 'PSBar.psd1') -ErrorAction Stop).ModuleVersion
    # Named NNN_name.sql, as Update-PSBarSchema reads them.
    $schemaVersion = 0
    foreach ($file in @(Get-ChildItem -Path (Join-Path -Path $moduleRoot -ChildPath 'Data\schema') -Filter '*.sql' -File -ErrorAction Stop)) {
        if (($file.Name -match '^(\d+)_.+\.sql$') -and ([int]$Matches[1] -gt $schemaVersion)) {
            $schemaVersion = [int]$Matches[1]
        }
    }

    # --- The configuration file, as Install-PSBar writes it -----------------------------------
    $endpointConfig = Get-PSBarEndpointConfig -CentralConfig $CentralConfig -LocationName ([string]$endpoint.LocationName) -LocationId $locationId
    $plainConfig = @{}
    foreach ($key in $endpointConfig.Keys) { $plainConfig[$key] = $endpointConfig[$key] }
    $null = Test-PSBarConfig -Config $plainConfig -ErrorAction Stop
    $configText = ConvertTo-PSBarEndpointConfigText -Config $endpointConfig

    # --- The Maintenance task -----------------------------------------------------------------
    $task = Get-PSBarTaskDefinition -Type Maintenance -Config $plainConfig
    $shortcut = Get-PSBarShortcutDefinition -HostRole Endpoint
    $roleGroups = @(foreach ($role in 'Teller', 'Manager', 'Admin') { @($endpointConfig.Roles[$role]) | ForEach-Object { [string]$_ } }) |
                  Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Sort-Object -Unique

    [PSCustomObject]@{
        PSTypeName        = 'PSBar.DesiredState'
        HostName          = [string]$endpoint.HostName
        LocationName      = [string]$endpoint.LocationName
        LocationId        = $locationId
        ModuleVersion     = $moduleVersion
        SchemaVersion     = $schemaVersion
        ConfigurationText = $configText
        ConfigurationHash = (Get-PSBarConfigurationHash -Text $configText)
        DataPath          = [string]$endpointConfig.DataPath
        LogPath           = [string]$endpointConfig.LogPath
        EventLogSource    = [string]$endpointConfig.EventLogSource
        ServiceAccount    = [string]$endpointConfig.ServiceAccount
        TaskPath          = [string]$task.TaskPath
        TaskName          = [string]$task.TaskName
        TaskTime          = [string]$task.Time
        RoleGroups        = @($roleGroups)
        ShortcutName      = [string]$shortcut.Name
        ShortcutProgram   = [string]$shortcut.Program
        ShortcutArguments = [string]$shortcut.Arguments
    }
}
