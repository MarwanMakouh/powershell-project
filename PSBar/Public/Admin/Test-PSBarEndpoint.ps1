function Test-PSBarEndpoint {
    <#
    .SYNOPSIS
        Checks the status of the bar locations, from the central host.

    .DESCRIPTION
        Runs on the central host and needs the Manager role; it only reads.
        Contacts all hosts with one Invoke-Command, in parallel up to
        -ThrottleLimit, and checks per host:

          - is the host reachable (a host without an answer gets
            Reachable $false and status 'Unreachable')
          - is PSBar installed, and is it the version of the central host
          - does the configuration have HostRole 'Endpoint', and the
            LocationId of the Location row of this host in the central
            database
          - does the database exist, with the schema version of this module
          - does the event source exist
          - how far the clock is off from the central host; more than
            ClockSkewThresholdSeconds in the configuration is a problem

        In the central database, also for a host that cannot be reached:

          - when the last successful sync was (LastSyncUtc: the end of the
            newest SyncLog row with status Synced or NothingToSync). Never,
            or more than StaleSyncHours hours ago, is a problem
          - whether the newest SyncLog row rejected rows (RowsRejected > 0);
            those rows stay open on the host until they are fixed
          - whether Get-PSBarStock -Location computes the stock of the
            location from the synchronized data, and shows a stock when
            counts of the location have arrived

        Every problem is added to Issues and gives status 'Warning'. A host
        without issues is 'Healthy'. A host that cannot be reached stays
        'Unreachable', with the problems of the central checks in Issues too.

        The clock difference is measured per host: the host sends its UTC
        time as the last step, and the central host notes the time at which
        that result arrives. The error is about the network delay of one
        answer (milliseconds), far below the threshold.

        Returns one object per host with HostName, Reachable, Status,
        InstalledVersion, ExpectedVersion, ClockSkewSeconds (positive: the
        host is ahead), SchemaVersion, LastSyncUtc, Issues and CheckedUtc.

    .PARAMETER ComputerName
        Hosts to check. Default: every HostName in Endpoints in the
        configuration.

    .PARAMETER Credential
        Account for the remote sessions. When omitted, the current account is
        used.

    .PARAMETER ThrottleLimit
        Maximum number of hosts contacted at the same time (1-100). Default:
        ThrottleLimit from the configuration.

    .EXAMPLE
        Test-PSBarEndpoint | Format-Table HostName, Status, InstalledVersion, ClockSkewSeconds, LastSyncUtc

        Shows the status of every bar location.

    .EXAMPLE
        Test-PSBarEndpoint | Where-Object Status -ne 'Healthy' | Select-Object HostName, Status, Issues

        Shows only the bar locations that need attention, with their issues.
    #>
    [CmdletBinding()]
    [OutputType('PSBar.EndpointStatus')]
    param (
        [ValidateNotNullOrEmpty()]
        [string[]]$ComputerName,

        [ValidateNotNull()]
        [pscredential]$Credential,

        [ValidateRange(1, 100)]
        [int]$ThrottleLimit
    )

    Assert-PSBarHostRole -HostRole Central -Reason 'The bar locations are checked from the central host.'
    Assert-PSBarPermission -Role Manager

    $config = Get-PSBarConfig -ErrorAction Stop
    if (-not $PSBoundParameters.ContainsKey('ComputerName')) {
        $ComputerName = @($config.Endpoints | ForEach-Object { [string]$_.HostName })
        if ($ComputerName.Count -eq 0) {
            Write-Warning 'There are no endpoints in the configuration (Endpoints), so there is nothing to check.'
            return
        }
    }
    if (-not $PSBoundParameters.ContainsKey('ThrottleLimit')) {
        $ThrottleLimit = [int]$config.ThrottleLimit
        if ($ThrottleLimit -lt 1) { $ThrottleLimit = 5 }
    }
    $threshold  = [int]$config.ClockSkewThresholdSeconds
    $staleHours = [int]$config.StaleSyncHours
    if ($staleHours -lt 1) { $staleHours = [int](Get-PSBarConfigDefault).StaleSyncHours }
    $culture    = [Globalization.CultureInfo]::InvariantCulture

    # --- What a healthy host looks like ---------------------------------------------------
    $moduleRoot = $script:PSBarModuleRoot
    $expectedVersion = [string](Import-PowerShellDataFile -Path (Join-Path -Path $moduleRoot -ChildPath 'PSBar.psd1') -ErrorAction Stop).ModuleVersion
    # The highest migration of this module, named NNN_name.sql like Update-PSBarSchema reads them.
    $expectedSchema = 0
    foreach ($file in @(Get-ChildItem -Path (Join-Path -Path $moduleRoot -ChildPath 'Data\schema') -Filter '*.sql' -File -ErrorAction Stop)) {
        if (($file.Name -match '^(\d+)_.+\.sql$') -and ([int]$Matches[1] -gt $expectedSchema)) {
            $expectedSchema = [int]$Matches[1]
        }
    }

    $hosts = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $seen  = @{}
    foreach ($name in $ComputerName) {
        $hostName = $name.Trim()
        if ([string]::IsNullOrEmpty($hostName) -or $seen.ContainsKey($hostName)) { continue }
        $seen[$hostName] = $true
        $hosts.Add($hostName)
    }

    # --- On the hosts, all at once -----------------------------------------------------------
    # The UTC time is taken as the very last step, right before the answer is sent.
    $remoteCheck = {
        $info = @{
            InstalledVersion  = $null
            HostRole          = $null
            LocationId        = $null
            DatabaseExists    = $false
            SchemaVersion     = $null
            EventSourceExists = $null
            Error             = ''
            UtcNow            = ''
        }

        $installed = @(Get-Module -ListAvailable -Name PSBar | Sort-Object -Property Version -Descending)
        if ($installed.Count -gt 0) {
            $info.InstalledVersion = $installed[0].Version.ToString()
            try {
                $module = Import-Module -Name $installed[0].Path -Force -PassThru -ErrorAction Stop
                $local = & $module {
                    $localConfig  = Get-PSBarConfig -Force -ErrorAction Stop
                    $databasePath = Get-PSBarDatabasePath
                    $exists       = Test-Path -Path $databasePath -PathType Leaf
                    $schema       = $null
                    if ($exists -and $script:PSBarSqliteAvailable) {
                        $schema = [int](Invoke-PSBarQuery -DataSource $databasePath -Query 'SELECT COALESCE(MAX(Version), 0) FROM SchemaVersion;' -As Scalar -ErrorAction Stop)
                    }
                    @{
                        HostRole       = [string]$localConfig.HostRole
                        LocationId     = [string]$localConfig.LocationId
                        DatabaseExists = $exists
                        SchemaVersion  = $schema
                        EventSource    = [string]$localConfig.EventLogSource
                    }
                }
                $info.HostRole       = $local.HostRole
                $info.LocationId     = $local.LocationId
                $info.DatabaseExists = $local.DatabaseExists
                $info.SchemaVersion  = $local.SchemaVersion
                try {
                    $info.EventSourceExists = [System.Diagnostics.EventLog]::SourceExists($local.EventSource)
                }
                catch {
                    # Without enough rights not every event log can be searched: unknown.
                    $info.EventSourceExists = $null
                }
            }
            catch {
                $info.Error = $_.Exception.Message
            }
        }

        $info.UtcNow = [DateTime]::UtcNow.ToString('o')
        New-Object -TypeName PSObject -Property $info
    }

    # SilentlyContinue on purpose: one host that cannot be reached must not
    # stop the check of the others. Errors are matched per host.
    $invokeParameters = @{
        ComputerName  = @($hosts)
        ThrottleLimit = $ThrottleLimit
        ScriptBlock   = $remoteCheck
        ErrorAction   = 'SilentlyContinue'
        ErrorVariable = 'remoteErrors'
    }
    if ($PSBoundParameters.ContainsKey('Credential')) {
        $invokeParameters['Credential'] = $Credential
    }

    $remoteErrors = $null
    $answers = New-Object -TypeName 'System.Collections.Generic.List[object]'
    try {
        # The arrival time of every answer, for the clock difference.
        Invoke-Command @invokeParameters | ForEach-Object {
            $answers.Add(@{ Result = $_; ArrivalUtc = [DateTime]::UtcNow })
        }
    }
    catch {
        $remoteErrors = @($remoteErrors) + @($_)
    }

    # --- Per host, in the central database: sync history and stock -------------------------------
    # Only the central database is read, so this also works for a host that
    # cannot be reached. Every value goes in as a parameter.
    $centralCheck = {
        param ($HostName)
        $found = @{
            LocationId    = $null
            LocationError = $null
            LastSyncUtc   = $null
            Issues        = New-Object -TypeName 'System.Collections.Generic.List[string]'
        }
        try {
            $location = @(Invoke-PSBarQuery -Query 'SELECT Id, Name FROM Location WHERE HostName = @HostName COLLATE NOCASE;' `
                                            -SqlParameters @{ HostName = $HostName } -ErrorAction Stop) | Select-Object -First 1
        }
        catch {
            $found.LocationError = $_.Exception.Message
            return $found
        }
        if ($null -eq $location) { return $found }
        $found.LocationId = [string]$location.Id
        $locationName     = [string]$location.Name
        $byLocation       = @{ LocationId = $found.LocationId }

        # Sync: the last successful run, and the newest run of any status.
        try {
            $lastSync = Invoke-PSBarQuery -As Scalar -SqlParameters $byLocation -ErrorAction Stop -Query @'
SELECT COALESCE(EndedUtc, StartedUtc) FROM SyncLog
 WHERE LocationId = @LocationId AND Status IN ('Synced', 'NothingToSync')
 ORDER BY StartedUtc DESC, Id DESC
 LIMIT 1;
'@
            if (($null -ne $lastSync) -and -not ($lastSync -is [DBNull])) { $found.LastSyncUtc = [string]$lastSync }

            if ($null -eq $found.LastSyncUtc) {
                $found.Issues.Add("Sync: $HostName was never synchronized successfully. Run Sync-PSBarData.")
            }
            else {
                $lastSyncTime = [DateTime]::Parse($found.LastSyncUtc, $culture,
                                                  [Globalization.DateTimeStyles]'AdjustToUniversal, AssumeUniversal')
                $hoursAgo = [math]::Round(([DateTime]::UtcNow - $lastSyncTime).TotalHours, 1)
                if ($hoursAgo -gt $staleHours) {
                    $found.Issues.Add("Sync: the last successful sync was $hoursAgo h ago ($($found.LastSyncUtc)), more than StaleSyncHours ($staleHours h).")
                }
            }

            $newest = @(Invoke-PSBarQuery -SqlParameters $byLocation -ErrorAction Stop -Query @'
SELECT StartedUtc, Status, RowsRejected FROM SyncLog
 WHERE LocationId = @LocationId
 ORDER BY StartedUtc DESC, Id DESC
 LIMIT 1;
'@) | Select-Object -First 1
            if (($null -ne $newest) -and ([int]$newest.RowsRejected -gt 0)) {
                $found.Issues.Add(("Sync: the last sync ($($newest.StartedUtc), $($newest.Status)) rejected $([int]$newest.RowsRejected) row(s); " +
                                   "they stay open on the host. See Get-PSBarSyncLog -Location '$locationName' -Last 1 | Format-List Message."))
            }
        }
        catch {
            $found.Issues.Add("Sync: the sync history could not be read from the central database: $($_.Exception.Message)")
        }

        # Stock: Get-PSBarStock must work on the synchronized data. The name
        # is escaped, because -Location takes wildcards. The warning about
        # products that were never counted is not a problem of the host.
        try {
            $stock = @(Get-PSBarStock -Location ([WildcardPattern]::Escape($locationName)) -ErrorAction Stop -WarningAction SilentlyContinue)
            $counts = [int](Invoke-PSBarQuery -As Scalar -SqlParameters $byLocation -ErrorAction Stop `
                                              -Query 'SELECT COUNT(*) FROM StockCount WHERE LocationId = @LocationId;')
            $known = @($stock | Where-Object { $null -ne $_.CurrentStock })
            if (($counts -gt 0) -and ($known.Count -eq 0)) {
                $found.Issues.Add("Stock: the central database has $counts count(s) of '$locationName', but Get-PSBarStock shows no stock.")
            }
        }
        catch {
            $found.Issues.Add("Stock: Get-PSBarStock could not compute the stock of '$locationName' on the central host: $($_.Exception.Message)")
        }
        $found
    }

    # --- Per host: compare with the central host -----------------------------------------------
    foreach ($hostName in $hosts) {
        $checkedUtc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', $culture)
        $issues = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $answer = $answers | Where-Object { $_.Result.PSComputerName -eq $hostName } | Select-Object -First 1
        $central = & $centralCheck $hostName

        if ($null -eq $answer) {
            $reason = Get-PSBarRemoteErrorMessage -ErrorRecord @($remoteErrors) -HostName $hostName -HostCount $hosts.Count
            $issues.Add("Unreachable: $reason")
            foreach ($issue in $central.Issues) { $issues.Add($issue) }
            Write-PSBarLog -Message "Endpoint ${hostName}: Unreachable. $($issues -join ' ')" -Level Warning
            [PSCustomObject]@{
                PSTypeName       = 'PSBar.EndpointStatus'
                HostName         = $hostName
                Reachable        = $false
                Status           = 'Unreachable'
                InstalledVersion = $null
                ExpectedVersion  = $expectedVersion
                ClockSkewSeconds = $null
                SchemaVersion    = $null
                LastSyncUtc      = $central.LastSyncUtc
                Issues           = $issues.ToArray()
                CheckedUtc       = $checkedUtc
            }
            continue
        }

        $result = $answer.Result

        # Clock: the time of the host minus the arrival time of its answer.
        $clockSkew = $null
        try {
            $remoteUtc = [DateTime]::Parse([string]$result.UtcNow, $culture,
                                           [Globalization.DateTimeStyles]::RoundtripKind).ToUniversalTime()
            $clockSkew = [math]::Round(($remoteUtc - $answer.ArrivalUtc).TotalSeconds, 1)
            if ([math]::Abs($clockSkew) -gt $threshold) {
                $issues.Add("Clock: $hostName differs $clockSkew s from the central host (threshold $threshold s).")
            }
        }
        catch {
            $issues.Add("Clock: the time of $hostName could not be read ('$($result.UtcNow)').")
        }

        if ([string]::IsNullOrEmpty([string]$result.InstalledVersion)) {
            $issues.Add('PSBar: not installed. Install it with Install-PSBar.')
        }
        else {
            if ([string]$result.InstalledVersion -ne $expectedVersion) {
                $issues.Add("PSBar: version $($result.InstalledVersion) is installed, the central host has $expectedVersion. Run Install-PSBar.")
            }
            if (-not [string]::IsNullOrEmpty([string]$result.Error)) {
                $issues.Add("PSBar: the module or the configuration could not be read: $($result.Error)")
            }
            else {
                if ($result.HostRole -ne 'Endpoint') {
                    $issues.Add("Configuration: HostRole is '$($result.HostRole)', expected 'Endpoint'.")
                }

                $expectedId = $central.LocationId
                if ($null -ne $central.LocationError) {
                    $issues.Add("Configuration: the Location of $hostName could not be read from the central database: $($central.LocationError)")
                }
                elseif ([string]::IsNullOrEmpty([string]$expectedId)) {
                    $issues.Add("Configuration: the central database has no Location for $hostName. Run Install-PSBar.")
                }
                elseif ([string]$result.LocationId -ne [string]$expectedId) {
                    $issues.Add("Configuration: LocationId is '$($result.LocationId)', the central database has '$expectedId'.")
                }

                if (-not $result.DatabaseExists) {
                    $issues.Add('Database: the database does not exist. Run Install-PSBar.')
                }
                elseif ([int]$result.SchemaVersion -ne $expectedSchema) {
                    $issues.Add("Database: schema version $($result.SchemaVersion), expected $expectedSchema.")
                }

                if ($result.EventSourceExists -eq $false) {
                    $issues.Add('Event log: the PSBar event source does not exist.')
                }
            }
        }

        foreach ($issue in $central.Issues) { $issues.Add($issue) }

        $status = 'Healthy'
        $level  = 'Info'
        if ($issues.Count -gt 0) {
            $status = 'Warning'
            $level  = 'Warning'
        }
        Write-PSBarLog -Message "Endpoint ${hostName}: $status. $($issues -join ' ')" -Level $level

        [PSCustomObject]@{
            PSTypeName       = 'PSBar.EndpointStatus'
            HostName         = $hostName
            Reachable        = $true
            Status           = $status
            InstalledVersion = $result.InstalledVersion
            ExpectedVersion  = $expectedVersion
            ClockSkewSeconds = $clockSkew
            SchemaVersion    = $result.SchemaVersion
            LastSyncUtc      = $central.LastSyncUtc
            Issues           = $issues.ToArray()
            CheckedUtc       = $checkedUtc
        }
    }
}
