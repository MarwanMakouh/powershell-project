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

        The scheduled task of the host, read on the host with
        Get-PSBarHostStatus (Maintenance on a bar location):

          - 'Task:' the task is not registered, disabled or cannot be read
          - 'LastRun:' its last run did not end with 0 (1 = warnings,
            2 = failed)
          - 'Backup:' there is no backup yet, or the last one is more than
            two days old (last-maintenance.json)

        Drift (version 1.2.0): every bar location is also compared with its
        desired state, as Test-PSBarConfiguration does. DriftCount is the
        number of resources that drifted ($null when the host could not be
        compared). Every Critical drift is an issue ('Drift:') and gives
        status 'Warning'; drift of severity Warning only counts in
        DriftCount. Repair-PSBarEndpoint corrects it.

        With -IncludeCentral the central host is checked too, locally: its
        DailyRun task (the same 'Task:' and 'LastRun:' checks), its backup,
        and the nightly run from last-run.json: 'LastRun:' when it never ran,
        failed, completed with warnings, or is older than StaleSyncHours.
        When the ServiceAccount is a group managed service account (version
        1.3.0, a name that ends with $), Test-ADServiceAccount checks that
        the central host can retrieve its password: 'ServiceAccount:' when it
        cannot, because then the DailyRun task cannot log on.

        Every problem is added to Issues and gives status 'Warning'. A host
        without issues is 'Healthy'. A host that cannot be reached stays
        'Unreachable', with the problems of the central checks in Issues too.

        The clock difference is measured per host: the host sends its UTC
        time as the last step, and the central host notes the time at which
        that result arrives. The error is about the network delay of one
        answer (milliseconds), far below the threshold.

        Returns one object per host with HostName, HostRole, Reachable,
        Status, InstalledVersion, ExpectedVersion, ClockSkewSeconds (positive:
        the host is ahead), SchemaVersion, LastSyncUtc, TaskState,
        LastTaskRunUtc, LastTaskResult, LastBackupUtc, LastRunUtc,
        LastRunStatus, DriftCount, Issues and CheckedUtc. The central host
        (with -IncludeCentral) comes last.

    .PARAMETER ComputerName
        Hosts to check. Default: every bar location of
        Get-PSBarEndpointList: Endpoints in the configuration, or the AD
        group EndpointGroup when EndpointSource is 'ADGroup'.

    .PARAMETER Credential
        Account for the remote sessions. When omitted, the current account is
        used.

    .PARAMETER ThrottleLimit
        Maximum number of hosts contacted at the same time (1-100). Default:
        ThrottleLimit from the configuration.

    .PARAMETER IncludeCentral
        Also check the central host itself: its DailyRun task, its backup and
        the last nightly run.

    .EXAMPLE
        Test-PSBarEndpoint | Format-Table HostName, Status, InstalledVersion, ClockSkewSeconds, LastSyncUtc

        Shows the status of every bar location.

    .EXAMPLE
        Test-PSBarEndpoint | Where-Object Status -ne 'Healthy' | Select-Object HostName, Status, Issues

        Shows only the bar locations that need attention, with their issues.

    .NOTES
        Role:     Manager, on the central host and on the bar locations.
        Runs on:  The central host.
        Changes:  Nothing, it only reads.

        The task codes in LastTaskResult are explained in Get-Help Get-
        PSBarHostStatus.

    .LINK
        about_PSBar
    #>
    [CmdletBinding()]
    [OutputType('PSBar.EndpointStatus')]
    param (
        [ValidateNotNullOrEmpty()]
        [string[]]$ComputerName,

        [ValidateNotNull()]
        [pscredential]$Credential,

        [ValidateRange(1, 100)]
        [int]$ThrottleLimit,

        [switch]$IncludeCentral
    )

    Assert-PSBarHostRole -HostRole Central -Reason 'The bar locations are checked from the central host.'
    Assert-PSBarPermission -Role Manager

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
            TaskState         = $null
            LastTaskRunUtc    = $null
            LastTaskResult    = $null
            LastBackupUtc     = $null
            HostStatusError   = ''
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

                # The scheduled task and the last backup. An older PSBar has no
                # Get-PSBarHostStatus: then the task stays unknown.
                if (Get-Command -Name Get-PSBarHostStatus -Module PSBar -ErrorAction SilentlyContinue) {
                    try {
                        $hostStatus = Get-PSBarHostStatus -ErrorAction Stop
                        $info.TaskState      = $hostStatus.TaskState
                        $info.LastTaskRunUtc = $hostStatus.LastTaskRunUtc
                        $info.LastTaskResult = $hostStatus.LastTaskResult
                        $info.LastBackupUtc  = $hostStatus.LastBackupUtc
                    }
                    catch {
                        $info.HostStatusError = $_.Exception.Message
                    }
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

    # --- Drift: every host compared with its desired state (version 1.2.0) -----------------------------
    # A host without a desired state (never installed) is not compared; its
    # other issues already say what is wrong.
    $drift = @()
    $driftFailure = ''
    try {
        $driftParameters = @{ HostName = @($hosts); ThrottleLimit = $ThrottleLimit; ErrorAction = 'SilentlyContinue' }
        if ($PSBoundParameters.ContainsKey('Credential')) { $driftParameters['Credential'] = $Credential }
        $drift = @(Get-PSBarDrift @driftParameters)
    }
    catch {
        $driftFailure = $_.Exception.Message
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

    # --- The scheduled task and the backup of one host ---------------------------------------------
    $taskChecks = {
        param ($TaskType, $TaskState, $LastTaskResult, $LastBackupUtc, $StatusError, $Fix)
        if (-not [string]::IsNullOrEmpty([string]$StatusError)) {
            "Task: the status of the $TaskType task could not be read: $StatusError"
        }
        elseif ([string]::IsNullOrEmpty([string]$TaskState)) {
            "Task: the $TaskType task could not be checked; this PSBar version has no Get-PSBarHostStatus. Run Install-PSBar."
        }
        elseif ($TaskState -eq 'NotRegistered') {
            "Task: the $TaskType task is not registered. $Fix"
        }
        elseif ($TaskState -eq 'Disabled') {
            "Task: the $TaskType task is disabled. Enable it with Enable-ScheduledTask -TaskPath '\PSBar\' -TaskName 'PSBar $TaskType'."
        }
        elseif ($TaskState -eq 'Unknown') {
            "Task: the state of the $TaskType task could not be read."
        }
        if (($null -ne $LastTaskResult) -and ([string]$LastTaskResult -ne '') -and ([int64]$LastTaskResult -ne 0)) {
            "LastRun: the last run of the $TaskType task ended with result $LastTaskResult ($('0x{0:X8}' -f [int64]$LastTaskResult); 0 = success, 1 = warnings, 2 = failed, 0x80070569 = the account may not log on as a batch job)."
        }
        if (-not [string]::IsNullOrEmpty([string]$StatusError) -or [string]::IsNullOrEmpty([string]$TaskState)) { return }
        if ([string]::IsNullOrEmpty([string]$LastBackupUtc)) {
            'Backup: there is no backup yet (no BackupUtc in last-maintenance.json).'
        }
        else {
            $backupTime = [DateTime]::Parse([string]$LastBackupUtc, $culture, [Globalization.DateTimeStyles]'AdjustToUniversal, AssumeUniversal')
            if (([DateTime]::UtcNow - $backupTime).TotalHours -gt 48) {
                "Backup: the last backup is from $LastBackupUtc, more than two days ago."
            }
        }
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
                HostRole         = 'Endpoint'
                Reachable        = $false
                Status           = 'Unreachable'
                InstalledVersion = $null
                ExpectedVersion  = $expectedVersion
                ClockSkewSeconds = $null
                SchemaVersion    = $null
                LastSyncUtc      = $central.LastSyncUtc
                TaskState        = $null
                LastTaskRunUtc   = $null
                LastTaskResult   = $null
                LastBackupUtc    = $null
                LastRunUtc       = $null
                LastRunStatus    = $null
                DriftCount       = $null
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

                foreach ($issue in @(& $taskChecks 'Maintenance' $result.TaskState $result.LastTaskResult $result.LastBackupUtc $result.HostStatusError `
                                         'Run Install-PSBar, which registers it, or Register-PSBarTask -Type Maintenance on the host.')) {
                    $issues.Add($issue)
                }
            }
        }

        foreach ($issue in $central.Issues) { $issues.Add($issue) }

        # Drift: count every drifted resource, an issue for every Critical one.
        $driftCount = $null
        if ($driftFailure) {
            $issues.Add("Drift: the desired state could not be compared: $driftFailure")
        }
        else {
            $hostDrift = @($drift | Where-Object { ($_.HostName -eq $hostName) -and ($_.Reachable -eq $true) })
            if ($hostDrift.Count -gt 0) {
                $drifted = @($hostDrift | Where-Object { $_.InDesiredState -eq $false })
                $driftCount = $drifted.Count
                foreach ($item in @($drifted | Where-Object { $_.Severity -eq 'Critical' })) {
                    $issues.Add("Drift: $($item.Resource) is not as desired: expected $($item.Expected), found $($item.Actual). Run Repair-PSBarEndpoint -ComputerName $hostName.")
                }
            }
        }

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
            HostRole         = 'Endpoint'
            Reachable        = $true
            Status           = $status
            InstalledVersion = $result.InstalledVersion
            ExpectedVersion  = $expectedVersion
            ClockSkewSeconds = $clockSkew
            SchemaVersion    = $result.SchemaVersion
            LastSyncUtc      = $central.LastSyncUtc
            TaskState        = $result.TaskState
            LastTaskRunUtc   = $result.LastTaskRunUtc
            LastTaskResult   = $result.LastTaskResult
            LastBackupUtc    = $result.LastBackupUtc
            LastRunUtc       = $null
            LastRunStatus    = $null
            DriftCount       = $driftCount
            Issues           = $issues.ToArray()
            CheckedUtc       = $checkedUtc
        }
    }

    # --- The central host itself, with -IncludeCentral ---------------------------------------------
    if (-not $IncludeCentral) { return }
    $checkedUtc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', $culture)
    $issues     = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $hostStatus = $null
    $schema     = $null
    try {
        $hostStatus = Get-PSBarHostStatus -ErrorAction Stop
    }
    catch {
        $issues.Add("Task: the status of the central host could not be read: $($_.Exception.Message)")
    }
    try {
        $schema = [int](Invoke-PSBarQuery -Query 'SELECT COALESCE(MAX(Version), 0) FROM SchemaVersion;' -As Scalar -ErrorAction Stop)
        if ($schema -ne $expectedSchema) { $issues.Add("Database: schema version $schema, expected $expectedSchema. Run Initialize-PSBarDatabase.") }
    }
    catch {
        $issues.Add("Database: the central database could not be read: $($_.Exception.Message)")
    }
    # A gMSA: can this host retrieve its password? Otherwise the DailyRun task cannot log on.
    $serviceAccount = [string]$config.ServiceAccount
    $isGmsa = Test-PSBarGmsaAccount -Account $serviceAccount
    if ($isGmsa) {
        $gmsa = Test-PSBarGmsaPasswordAccess -Account $serviceAccount
        if (-not $gmsa.Usable) {
            $issues.Add(("ServiceAccount: the central host cannot retrieve the password of the gMSA ${serviceAccount} ($($gmsa.Reason)), " +
                         'so the DailyRun task cannot log on. Check PrincipalsAllowedToRetrieveManagedPassword of the gMSA and run ' +
                         "Install-ADServiceAccount $($serviceAccount.Split('\')[-1]) on this host."))
        }
    }
    $registerHint = "Register it with Register-PSBarTask -Type DailyRun -Credential (Get-Credential -UserName '$serviceAccount')."
    if ($isGmsa) { $registerHint = 'Register it with Register-PSBarTask -Type DailyRun (a gMSA needs no -Credential).' }
    if ($null -ne $hostStatus) {
        foreach ($issue in @(& $taskChecks 'DailyRun' $hostStatus.TaskState $hostStatus.LastTaskResult $hostStatus.LastBackupUtc '' $registerHint)) {
            $issues.Add($issue)
        }
        # The nightly run itself, from last-run.json.
        $staleSyncHours = [int]$config.StaleSyncHours
        if ($staleSyncHours -lt 1) { $staleSyncHours = [int](Get-PSBarConfigDefault).StaleSyncHours }
        if ([string]::IsNullOrEmpty([string]$hostStatus.LastRunStatus)) {
            $issues.Add('LastRun: the nightly run has not run yet (no last-run.json).')
        }
        else {
            if ($hostStatus.LastRunStatus -eq 'Failed') {
                $issues.Add("LastRun: the nightly run of $($hostStatus.LastRunUtc) failed. See last-run.json or the daily report.")
            }
            elseif ($hostStatus.LastRunStatus -eq 'CompletedWithWarnings') {
                $issues.Add("LastRun: the nightly run of $($hostStatus.LastRunUtc) completed with warnings. See the daily report.")
            }
            $runTime = [DateTime]::Parse([string]$hostStatus.LastRunUtc, $culture, [Globalization.DateTimeStyles]'AdjustToUniversal, AssumeUniversal')
            if (([DateTime]::UtcNow - $runTime).TotalHours -gt $staleSyncHours) {
                $issues.Add("LastRun: the last nightly run is from $($hostStatus.LastRunUtc), more than StaleSyncHours ($staleSyncHours h) ago.")
            }
        }
    }

    $status = 'Healthy'
    $level  = 'Info'
    if ($issues.Count -gt 0) {
        $status = 'Warning'
        $level  = 'Warning'
    }
    Write-PSBarLog -Message "Central host ${env:COMPUTERNAME}: $status. $($issues -join ' ')" -Level $level
    [PSCustomObject]@{
        PSTypeName       = 'PSBar.EndpointStatus'
        HostName         = $env:COMPUTERNAME
        HostRole         = 'Central'
        Reachable        = $true
        Status           = $status
        InstalledVersion = $expectedVersion
        ExpectedVersion  = $expectedVersion
        ClockSkewSeconds = 0
        SchemaVersion    = $schema
        LastSyncUtc      = $null
        TaskState        = $(if ($hostStatus) { $hostStatus.TaskState })
        LastTaskRunUtc   = $(if ($hostStatus) { $hostStatus.LastTaskRunUtc })
        LastTaskResult   = $(if ($hostStatus) { $hostStatus.LastTaskResult })
        LastBackupUtc    = $(if ($hostStatus) { $hostStatus.LastBackupUtc })
        LastRunUtc       = $(if ($hostStatus) { $hostStatus.LastRunUtc })
        LastRunStatus    = $(if ($hostStatus) { $hostStatus.LastRunStatus })
        DriftCount       = $null
        Issues           = $issues.ToArray()
        CheckedUtc       = $checkedUtc
    }
}
