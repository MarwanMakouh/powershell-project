function Get-PSBarEndpointConfig {
    <#
    .SYNOPSIS
        Builds the configuration for one endpoint from the central configuration.

    .DESCRIPTION
        Helper of Install-PSBar. Returns an ordered dictionary with every key
        that Test-PSBarConfig requires, in the order of the example file:
          - HostRole 'Endpoint', LocationName and LocationId of this endpoint
          - DataPath, LogPath, LogLevel, EventLogSource, ThrottleLimit,
            ClockSkewThresholdSeconds, Categories, Roles and Mail copied from
            the central configuration (deep copies, so the central one is
            never changed)
          - Endpoints as an empty list: an endpoint manages no other hosts
          - ServiceAccount, ScheduleTime and BackupRetentionDays of the
            central configuration, when they are set

        Pass the central configuration as read from the file, not from the
        cache: the cache has %NAME% in the paths already expanded for the
        central host.

    .PARAMETER CentralConfig
        The central configuration (Import-PowerShellDataFile of the file).

    .PARAMETER LocationName
        Name of the bar location.

    .PARAMETER LocationId
        Id of the Location row in the central database.

    .EXAMPLE
        $central = Import-PowerShellDataFile -Path (Resolve-PSBarConfigPath)
        $config  = Get-PSBarEndpointConfig -CentralConfig $central -LocationName 'Cafetaria' -LocationId $locationId
        ConvertTo-PSBarPsd1 -InputObject $config

        Shows the configuration file for the cafetaria.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [hashtable]$CentralConfig,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$LocationName,

        [Parameter(Mandatory = $true)]
        [guid]$LocationId
    )

    $endpointConfig = [ordered]@{
        HostRole                  = 'Endpoint'
        LocationName              = $LocationName
        LocationId                = $LocationId.ToString()
        DataPath                  = [string]$CentralConfig.DataPath
        LogPath                   = [string]$CentralConfig.LogPath
        LogLevel                  = [string]$CentralConfig.LogLevel
        EventLogSource            = [string]$CentralConfig.EventLogSource
        ThrottleLimit             = [int]$CentralConfig.ThrottleLimit
        ClockSkewThresholdSeconds = [int]$CentralConfig.ClockSkewThresholdSeconds
        # No @( ) around Copy-PSBarData: it returns the list as one object
        # already, and @( ) would put that list inside another list.
        Categories                = (Copy-PSBarData -InputObject $CentralConfig.Categories)
        Endpoints                 = @()
        Roles                     = (Copy-PSBarData -InputObject $CentralConfig.Roles)
        Mail                      = (Copy-PSBarData -InputObject $CentralConfig.Mail)
    }
    # The maintenance task of the endpoint runs one hour after ScheduleTime and
    # keeps its backups BackupRetentionDays days: the same as on the central host.
    foreach ($key in @('ScheduleTime', 'BackupRetentionDays')) {
        if ($CentralConfig.ContainsKey($key)) { $endpointConfig[$key] = $CentralConfig[$key] }
    }
    # The service account of the central host, so the endpoint knows which
    # account Install-PSBar gave rights. Only when it is set.
    if (-not [string]::IsNullOrWhiteSpace([string]$CentralConfig.ServiceAccount)) {
        $endpointConfig['ServiceAccount'] = [string]$CentralConfig.ServiceAccount
    }
    $endpointConfig
}
