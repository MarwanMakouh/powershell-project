function Sync-PSBarData {
    <#
    .SYNOPSIS
        Synchronizes the bar locations with the central host.

    .DESCRIPTION
        Runs on the central host and needs the Manager role. For the bar
        locations in -ComputerName it:

          1. Opens one PSSession per host, in parallel (-ThrottleLimit). A
             host without a session is 'Unreachable'; the others go on.
          2. Pushes the catalog (Get-PSBarCatalog for the location of each
             host) to all hosts in one parallel call, where
             Import-PSBarCatalog loads it. Skipped with -SkipCatalog. A
             failing catalog gives a note in Message, but the data is still
             pulled.
          3. Pulls the pending data with Export-PSBarPendingData on all hosts
             at the same time.
          4. Per host, one after the other (SQLite has one writer at a time):
             Merge-PSBarPendingData saves the data centrally, then
             Complete-PSBarSync marks the accepted rows on the host.
          5. A host with more data (HasMore) gets another round of 3 and 4,
             up to 20 rounds per sync. What is left comes with the next sync.
          6. Compares the UTC time of each host with the central UTC time.
             More than ClockSkewThresholdSeconds gives a warning in Message
             and in the log. The times in the data are never changed.
          7. Writes one SyncLog row per host: 'Running' at the start, the
             final status at the end, also when the host failed.

        Status per host:
          Synced               everything is in and confirmed
          NothingToSync        the host had nothing waiting
          PartiallySynced      rows were rejected (they stay open on the host),
                               the 20 rounds were used up, or the connection
                               was lost after the first round
          PendingConfirmation  saved centrally, but the host did not confirm.
                               Not a problem: the rows come again with the next
                               sync, are ignored centrally and confirmed then
          Unreachable          no connection with the host
          Failed               saving centrally failed (the rows stay open on
                               the host), the host has no Location row, or
                               PSBar does not work on the host

        A host that fails never stops the others. Every step is logged with
        Write-PSBarLog.

        Returns one PSBar.SyncResult object per host with HostName, Status,
        CountsPulled, DeliveriesPulled, RowsRejected, ClockSkewSeconds,
        DurationSeconds and Message. CountsPulled and DeliveriesPulled count
        the rows that are new on the central host; RowsRejected counts every
        refused row once. Under -WhatIf, or when a host is not confirmed,
        that host is not contacted and returns no object.

        Known limitations:
          - Saving runs one host after the other, so with many hosts the sync
            takes as long as all their saves together. Pulling is parallel.
          - DurationSeconds is counted from the start of the sync, because
            the hosts are handled together.

    .PARAMETER ComputerName
        Hosts to synchronize. Default: every bar location of
        Get-PSBarEndpointList: Endpoints in the configuration, or the AD
        group EndpointGroup when EndpointSource is 'ADGroup'. A host needs a Location row (made by Install-PSBar).

    .PARAMETER Credential
        Account for the remote sessions. When omitted, the current account is
        used. On the hosts it needs the Manager role.

    .PARAMETER ThrottleLimit
        Maximum number of hosts contacted at the same time (1-100). Default:
        ThrottleLimit from the configuration.

    .PARAMETER SkipCatalog
        Do not push the catalog; only pull the data.

    .EXAMPLE
        Sync-PSBarData | Format-Table

        Synchronizes every bar location and shows the result per host.

    .EXAMPLE
        Sync-PSBarData -ComputerName PSBAR-CAFE -SkipCatalog -Verbose

        Only pulls the data of the cafetaria, without pushing the catalog.

    .NOTES
        Role:     Manager, on the central host and on the bar locations.
        Runs on:  The central host.
        Changes:  The central database (data and SyncLog) and SyncedUtc on
                  the bar locations.

        The nightly run (Invoke-PSBarScheduledRun) calls it. Run it by
        hand to synchronize right away.

    .LINK
        about_PSBar
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType('PSBar.SyncResult')]
    param (
        [ValidateNotNullOrEmpty()]
        [string[]]$ComputerName,

        [ValidateNotNull()]
        [pscredential]$Credential,

        [ValidateRange(1, 100)]
        [int]$ThrottleLimit,

        [switch]$SkipCatalog
    )

    # --- Conditions -------------------------------------------------------------------
    Assert-PSBarHostRole -HostRole Central -Reason 'The bar locations are synchronized from the central host.'
    Assert-PSBarPermission -Role Manager

    $config = Get-PSBarConfig -ErrorAction Stop
    if (-not $PSBoundParameters.ContainsKey('ComputerName')) {
        $ComputerName = @(Get-PSBarEndpointList -Config $config -ErrorAction Stop | ForEach-Object { $_.HostName })
        if ($ComputerName.Count -eq 0) {
            Write-Warning 'There are no endpoints in the configuration (Endpoints, or the AD group of EndpointGroup), so there is nothing to synchronize.'
            return
        }
    }
    if (-not $PSBoundParameters.ContainsKey('ThrottleLimit')) {
        $ThrottleLimit = [int]$config.ThrottleLimit
        if ($ThrottleLimit -lt 1) { $ThrottleLimit = 5 }
    }
    $credentialParameter = @{}
    if ($PSBoundParameters.ContainsKey('Credential')) {
        $credentialParameter['Credential'] = $Credential
    }
    $threshold = [int]$config.ClockSkewThresholdSeconds
    $batchSize = [int]$config.SyncBatchSize
    $maxRounds = 20
    $syncClock = [Diagnostics.Stopwatch]::StartNew()
    $isoFormat = 'yyyy-MM-ddTHH:mm:ssZ'
    $culture   = [Globalization.CultureInfo]::InvariantCulture

    # --- One state per host, in the order given ------------------------------------------------
    $hosts = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $state = @{}
    foreach ($name in $ComputerName) {
        $hostName = $name.Trim()
        if ([string]::IsNullOrEmpty($hostName) -or $state.ContainsKey($hostName)) { continue }
        # Under -WhatIf, or when not confirmed, the host is left out completely.
        if (-not $PSCmdlet.ShouldProcess($hostName, 'Synchronize: push the catalog, pull the pending data and confirm it')) {
            continue
        }
        $hosts.Add($hostName)
        $state[$hostName] = @{
            Done             = $false
            Status           = $null
            LocationId       = $null
            SyncLogId        = $null
            StartedUtc       = [DateTime]::UtcNow.ToString($isoFormat, $culture)
            CountsPulled     = 0
            DeliveriesPulled = 0
            AlreadyPresent   = 0
            RowsSeen         = 0
            Rounds           = 0
            Rejected         = @{}      # Id -> reason, so a row that comes back counts once
            ClockSkew        = $null
            Notes            = New-Object -TypeName 'System.Collections.Generic.List[string]'
            Message          = ''
            DurationSeconds  = 0
        }
    }
    if ($hosts.Count -eq 0) { return }

    # Ends the work for one host: final status, SyncLog row and log entry.
    $complete = {
        param ($HostName, $Status, $Message)
        $entry = $state[$HostName]
        $entry.Status          = $Status
        $entry.Done            = $true
        $entry.DurationSeconds = [math]::Round($syncClock.Elapsed.TotalSeconds, 1)
        $parts = @($entry.Notes) + @($Message) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
        $entry.Message = ($parts -join ' ')

        if ($null -ne $entry.SyncLogId) {
            $skewSeconds = $null
            if ($null -ne $entry.ClockSkew) { $skewSeconds = [int][math]::Round($entry.ClockSkew) }
            try {
                $null = Invoke-PSBarQuery -As NonQuery -ErrorAction Stop -SqlParameters @{
                    Id               = $entry.SyncLogId
                    EndedUtc         = [DateTime]::UtcNow.ToString($isoFormat, $culture)
                    Status           = $Status
                    RowsPulled       = $entry.CountsPulled + $entry.DeliveriesPulled
                    CountsPulled     = $entry.CountsPulled
                    DeliveriesPulled = $entry.DeliveriesPulled
                    RowsRejected     = $entry.Rejected.Count
                    ClockSkewSec     = (ConvertTo-PSBarDbValue -Value $skewSeconds)
                    Message          = (ConvertTo-PSBarDbValue -Value $entry.Message)
                } -Query @'
UPDATE SyncLog
   SET EndedUtc = @EndedUtc, Status = @Status, RowsPulled = @RowsPulled, CountsPulled = @CountsPulled,
       DeliveriesPulled = @DeliveriesPulled, RowsRejected = @RowsRejected, ClockSkewSec = @ClockSkewSec,
       Message = @Message
 WHERE Id = @Id;
'@
            }
            catch {
                $entry.Message += " The SyncLog row could not be updated: $($_.Exception.Message)"
            }
        }

        $level = 'Info'
        if (@('Failed', 'Unreachable') -contains $Status) { $level = 'Error' }
        elseif (@('PartiallySynced', 'PendingConfirmation') -contains $Status) { $level = 'Warning' }
        Write-PSBarLog -Message "Sync-PSBarData ${HostName}: $Status. $($entry.Message)" -Level $level
    }
    $active = { @($hosts | Where-Object { -not $state[$_].Done }) }

    # Status and summary of a host from what its rounds brought in. It only
    # computes; the caller ends the host once with $complete.
    $outcomeOf = {
        param ($HostName)
        $entry = $state[$HostName]
        $summary = "Pulled $($entry.CountsPulled) count(s) and $($entry.DeliveriesPulled) delivery(ies) in $($entry.Rounds) round(s)."
        if ($entry.AlreadyPresent -gt 0) {
            $summary += " $($entry.AlreadyPresent) row(s) were already on the central host and are now confirmed."
        }
        $status = 'Synced'
        if ($entry.Rejected.Count -gt 0) {
            $status  = 'PartiallySynced'
            $reasons = @($entry.Rejected.Keys | Sort-Object | ForEach-Object { "$_ ($($entry.Rejected[$_]))" })
            $summary += " $($entry.Rejected.Count) row(s) were rejected and stay open on the host: $($reasons -join '; ')"
        }
        elseif ($entry.RowsSeen -eq 0) {
            $status  = 'NothingToSync'
            $summary = 'Nothing to synchronize.'
        }
        @{ Status = $status; Summary = $summary }
    }

    # --- The scripts that run on the hosts ------------------------------------------------------
    # Each one loads the installed PSBar module and reports success or the
    # error as data, so a failing command is told apart from a host that is
    # gone. Results that hold lists in lists are serialized with depth 5,
    # because remoting would turn the deeper levels into text.
    $catalogScript = {
        param ($catalogs)
        try {
            $null = Import-Module -Name PSBar -ErrorAction Stop
            $locationId = ([string](Get-PSBarConfig -Force -ErrorAction Stop).LocationId).ToLowerInvariant()
            $xml = $catalogs[$locationId]
            if ([string]::IsNullOrEmpty($xml)) { throw "There is no catalog for location '$locationId'." }
            $catalog = [System.Management.Automation.PSSerializer]::Deserialize($xml)
            $import  = @(Import-PSBarCatalog -Catalog $catalog -Confirm:$false -ErrorAction Stop)
            $summary = ($import | ForEach-Object { "$($_.Type) $($_.Inserted) new, $($_.Updated) updated" }) -join ', '
            New-Object -TypeName PSObject -Property @{ Success = $true; Error = ''; Summary = $summary }
        }
        catch {
            New-Object -TypeName PSObject -Property @{ Success = $false; Error = $_.Exception.Message; Summary = '' }
        }
    }
    $exportScript = {
        param ($batchSize)
        try {
            $null = Import-Module -Name PSBar -ErrorAction Stop
            $data = Export-PSBarPendingData -BatchSize $batchSize -ErrorAction Stop
            New-Object -TypeName PSObject -Property @{
                Success = $true
                Error   = ''
                Data    = [System.Management.Automation.PSSerializer]::Serialize($data, 5)
            }
        }
        catch {
            New-Object -TypeName PSObject -Property @{ Success = $false; Error = $_.Exception.Message; Data = $null }
        }
    }
    $confirmScript = {
        param ($countIds, $deliveryIds)
        try {
            $null = Import-Module -Name PSBar -ErrorAction Stop
            $done = Complete-PSBarSync -CountId $countIds -DeliveryId $deliveryIds -Confirm:$false -ErrorAction Stop
            New-Object -TypeName PSObject -Property @{
                Success = $true; Error = ''; CountsUpdated = $done.CountsUpdated; DeliveriesUpdated = $done.DeliveriesUpdated
            }
        }
        catch {
            New-Object -TypeName PSObject -Property @{ Success = $false; Error = $_.Exception.Message; CountsUpdated = 0; DeliveriesUpdated = 0 }
        }
    }

    $sessions = @{}
    $fatal    = $null
    try {
        # --- 0. Location and SyncLog row per host ---------------------------------------------
        foreach ($hostName in $hosts) {
            $entry = $state[$hostName]
            try {
                $locationId = Invoke-PSBarQuery -As Scalar -ErrorAction Stop -SqlParameters @{ HostName = $hostName } `
                                                -Query 'SELECT Id FROM Location WHERE HostName = @HostName COLLATE NOCASE;'
                if ([string]::IsNullOrEmpty([string]$locationId)) {
                    & $complete $hostName 'Failed' "The central database has no Location for $hostName. Install it first with Install-PSBar."
                    continue
                }
                $entry.LocationId = ([string]$locationId).ToLowerInvariant()
                $syncLogId = [guid]::NewGuid().ToString()
                $null = Invoke-PSBarQuery -As NonQuery -ErrorAction Stop `
                    -Query "INSERT INTO SyncLog (Id, LocationId, StartedUtc, Status) VALUES (@Id, @LocationId, @StartedUtc, 'Running');" `
                    -SqlParameters @{ Id = $syncLogId; LocationId = $entry.LocationId; StartedUtc = $entry.StartedUtc }
                $entry.SyncLogId = $syncLogId
                Write-PSBarLog -Message "Sync-PSBarData ${hostName}: started (SyncLog $syncLogId)." -Level Info
            }
            catch {
                & $complete $hostName 'Failed' "Could not prepare the sync in the central database: $($_.Exception.Message)"
            }
        }

        # --- 1. Sessions, opened in parallel -------------------------------------------------
        # SilentlyContinue on purpose: one host without a session must not
        # stop the others. The errors are matched per host.
        $toConnect = @(& $active)
        if ($toConnect.Count -gt 0) {
            $sessionErrors = $null
            $opened = New-Object -TypeName 'System.Collections.Generic.List[object]'
            try {
                New-PSSession -ComputerName $toConnect -ThrottleLimit $ThrottleLimit @credentialParameter `
                              -ErrorAction SilentlyContinue -ErrorVariable sessionErrors |
                    ForEach-Object { $opened.Add($_) }
            }
            catch {
                $sessionErrors = @($sessionErrors) + @($_)
            }
            foreach ($session in $opened) {
                $match = @($toConnect | Where-Object { $_ -eq $session.ComputerName })
                if ($match.Count -gt 0) { $sessions[$match[0]] = $session }
            }
            foreach ($hostName in $toConnect) {
                if (-not $sessions.ContainsKey($hostName)) {
                    $reason = Get-PSBarRemoteErrorMessage -ErrorRecord @($sessionErrors) -HostName $hostName -HostCount $toConnect.Count
                    & $complete $hostName 'Unreachable' "Could not open a session: $reason"
                }
                else {
                    Write-PSBarLog -Message "Sync-PSBarData ${hostName}: session opened." -Level Debug
                }
            }
        }

        # --- 2. Catalog, pushed to all hosts in one parallel call ---------------------------------
        $toPush = @(& $active)
        if ($SkipCatalog) {
            Write-PSBarLog -Message 'Sync-PSBarData: catalog not pushed (-SkipCatalog).' -Level Info
        }
        elseif ($toPush.Count -gt 0) {
            # Per location its own catalog, as serialized text; each host takes
            # the one of its LocationId.
            $catalogs = @{}
            foreach ($hostName in @($toPush)) {
                try {
                    $catalog = Get-PSBarCatalog -LocationId $state[$hostName].LocationId -ErrorAction Stop
                    $catalogs[$state[$hostName].LocationId] = [System.Management.Automation.PSSerializer]::Serialize($catalog, 5)
                }
                catch {
                    $state[$hostName].Notes.Add("The catalog could not be made: $($_.Exception.Message)")
                    Write-PSBarLog -Message "Sync-PSBarData ${hostName}: the catalog could not be made: $($_.Exception.Message)" -Level Warning
                }
            }
            $pushTo = @($toPush | Where-Object { $catalogs.ContainsKey($state[$_].LocationId) })
            if ($pushTo.Count -gt 0) {
                $catalogErrors  = $null
                $catalogResults = New-Object -TypeName 'System.Collections.Generic.List[object]'
                try {
                    Invoke-Command -Session @($pushTo | ForEach-Object { $sessions[$_] }) -ThrottleLimit $ThrottleLimit `
                                   -ScriptBlock $catalogScript -ArgumentList $catalogs `
                                   -ErrorAction SilentlyContinue -ErrorVariable catalogErrors |
                        ForEach-Object { $catalogResults.Add($_) }
                }
                catch {
                    $catalogErrors = @($catalogErrors) + @($_)
                }
                foreach ($hostName in $pushTo) {
                    $answer = $catalogResults | Where-Object { $_.PSComputerName -eq $sessions[$hostName].ComputerName } | Select-Object -First 1
                    if ($null -eq $answer) {
                        $reason = Get-PSBarRemoteErrorMessage -ErrorRecord @($catalogErrors) -HostName $hostName -HostCount $pushTo.Count
                        $state[$hostName].Notes.Add("The catalog was not pushed: $reason")
                        Write-PSBarLog -Message "Sync-PSBarData ${hostName}: the catalog was not pushed: $reason" -Level Warning
                    }
                    elseif (-not $answer.Success) {
                        $state[$hostName].Notes.Add("The catalog was not loaded: $($answer.Error)")
                        Write-PSBarLog -Message "Sync-PSBarData ${hostName}: the catalog was not loaded: $($answer.Error)" -Level Warning
                    }
                    else {
                        Write-PSBarLog -Message "Sync-PSBarData ${hostName}: catalog loaded ($($answer.Summary))." -Level Info
                    }
                }
            }
        }

        # --- 3, 4 and 5. Rounds: pull in parallel, save and confirm per host ----------------------
        $pending = @(& $active)
        for ($round = 1; ($round -le $maxRounds) -and ($pending.Count -gt 0); $round++) {
            $exportErrors = $null
            $answers = New-Object -TypeName 'System.Collections.Generic.List[object]'
            try {
                # The arrival time of every answer, for the clock difference.
                Invoke-Command -Session @($pending | ForEach-Object { $sessions[$_] }) -ThrottleLimit $ThrottleLimit `
                               -ScriptBlock $exportScript -ArgumentList $batchSize `
                               -ErrorAction SilentlyContinue -ErrorVariable exportErrors |
                    ForEach-Object { $answers.Add(@{ Result = $_; ArrivalUtc = [DateTime]::UtcNow }) }
            }
            catch {
                $exportErrors = @($exportErrors) + @($_)
            }

            $next = New-Object -TypeName 'System.Collections.Generic.List[string]'
            foreach ($hostName in $pending) {
                $entry   = $state[$hostName]
                $session = $sessions[$hostName]
                $answer  = $answers | Where-Object { $_.Result.PSComputerName -eq $session.ComputerName } | Select-Object -First 1

                # --- No answer, or PSBar failed on the host ---
                if ($null -eq $answer) {
                    $reason = Get-PSBarRemoteErrorMessage -ErrorRecord @($exportErrors) -HostName $hostName -HostCount $pending.Count
                    if ($round -eq 1) {
                        & $complete $hostName 'Unreachable' "No answer while pulling the data: $reason"
                    }
                    else {
                        # The earlier rounds are in; only the rest is missing.
                        $outcome = & $outcomeOf $hostName
                        & $complete $hostName 'PartiallySynced' "$($outcome.Summary) The connection was lost in round ${round}: $reason The rest comes with the next sync."
                    }
                    continue
                }
                if (-not $answer.Result.Success) {
                    & $complete $hostName 'Failed' "Export-PSBarPendingData failed on the host: $($answer.Result.Error)"
                    continue
                }

                try {
                    $data = [System.Management.Automation.PSSerializer]::Deserialize([string]$answer.Result.Data)
                }
                catch {
                    & $complete $hostName 'Failed' "The answer of the host could not be read: $($_.Exception.Message)"
                    continue
                }
                $entry.Rounds = $round
                $rowCount = @($data.Counts | Where-Object { $null -ne $_ }).Count + @($data.Deliveries | Where-Object { $null -ne $_ }).Count
                $entry.RowsSeen += $rowCount

                # --- Clock, measured on the first answer ---
                if ($round -eq 1) {
                    try {
                        $remoteUtc = [DateTime]::Parse([string]$data.UtcNow, $culture, [Globalization.DateTimeStyles]::RoundtripKind).ToUniversalTime()
                        $entry.ClockSkew = [math]::Round(($remoteUtc - $answer.ArrivalUtc).TotalSeconds, 1)
                        if ([math]::Abs($entry.ClockSkew) -gt $threshold) {
                            $warning = "Clock: $hostName differs $($entry.ClockSkew) s from the central host (threshold $threshold s). The times in the data are kept as they are."
                            $entry.Notes.Add($warning)
                            Write-PSBarLog -Message "Sync-PSBarData ${hostName}: $warning" -Level Warning
                        }
                    }
                    catch {
                        $entry.Notes.Add("Clock: the time of $hostName could not be read ('$($data.UtcNow)').")
                    }
                }
                Write-PSBarLog -Message "Sync-PSBarData ${hostName}: round ${round} pulled $rowCount row(s); more: $($data.HasMore)." -Level Info

                # --- Save centrally ---
                try {
                    $merge = Merge-PSBarPendingData -InputObject $data -ErrorAction Stop
                }
                catch {
                    & $complete $hostName 'Failed' "Saving on the central host failed; the rows stay open on the host and come again with the next sync. $($_.Exception.Message)"
                    continue
                }
                $entry.CountsPulled     += [int]$merge.CountsInserted
                $entry.DeliveriesPulled += [int]$merge.DeliveriesInserted
                $entry.AlreadyPresent   += [int]$merge.CountsAlreadyPresent + [int]$merge.DeliveriesAlreadyPresent
                foreach ($rejectedRow in @($merge.Rejected)) {
                    $entry.Rejected[[string]$rejectedRow.Id] = "$($rejectedRow.Type): $($rejectedRow.Reason)"
                }

                # --- Confirm on the host ---
                # @($null) would be one empty Id, so empty values are left out.
                $countIds    = [string[]]@($merge.AcceptedCountIds | Where-Object { -not [string]::IsNullOrEmpty($_) })
                $deliveryIds = [string[]]@($merge.AcceptedDeliveryIds | Where-Object { -not [string]::IsNullOrEmpty($_) })
                $accepted    = $countIds.Count + $deliveryIds.Count
                if ($accepted -gt 0) {
                    $confirmation = $null
                    $confirmError = ''
                    try {
                        $confirmation = Invoke-Command -Session $session -ScriptBlock $confirmScript -ArgumentList $countIds, $deliveryIds -ErrorAction Stop
                        if (-not $confirmation.Success) { $confirmError = [string]$confirmation.Error }
                    }
                    catch {
                        $confirmError = $_.Exception.Message
                    }
                    if ($confirmError) {
                        & $complete $hostName 'PendingConfirmation' ("Saved $accepted row(s) on the central host, but the host did not confirm them: $confirmError " +
                                                                    'They come again with the next sync and are confirmed then.')
                        continue
                    }
                    Write-PSBarLog -Message "Sync-PSBarData ${hostName}: confirmed $($confirmation.CountsUpdated) count(s) and $($confirmation.DeliveriesUpdated) delivery(ies)." -Level Info
                }

                # --- Another round? ---
                if ($data.HasMore) {
                    if ($accepted -eq 0) {
                        # Only rejected rows in a full batch: they stay first in
                        # line, so another round would bring the same rows.
                        $outcome = & $outcomeOf $hostName
                        & $complete $hostName 'PartiallySynced' ("$($outcome.Summary) The batch held only rejected rows, so the sync stopped. " +
                                                                'Fix them centrally, for example add the missing products.')
                        continue
                    }
                    $next.Add($hostName)
                }
                else {
                    $outcome = & $outcomeOf $hostName
                    & $complete $hostName $outcome.Status $outcome.Summary
                }
            }
            $pending = $next
        }

        # Still more after the last round: the rest comes with the next sync.
        foreach ($hostName in @($pending)) {
            $outcome = & $outcomeOf $hostName
            & $complete $hostName 'PartiallySynced' "$($outcome.Summary) Stopped after $maxRounds rounds; the rest comes with the next sync."
        }
    }
    catch {
        $fatal = $_
    }
    finally {
        foreach ($session in $sessions.Values) {
            Remove-PSSession -Session $session -ErrorAction SilentlyContinue
        }
    }

    # A host that did not get to the end (unexpected error) still gets a result and a SyncLog row.
    foreach ($hostName in @(& $active)) {
        $reason = 'The sync stopped unexpectedly.'
        if ($null -ne $fatal) { $reason = "The sync stopped unexpectedly: $($fatal.Exception.Message)" }
        & $complete $hostName 'Failed' $reason
    }

    foreach ($hostName in $hosts) {
        $entry = $state[$hostName]
        $skew = $entry.ClockSkew
        [PSCustomObject]@{
            PSTypeName       = 'PSBar.SyncResult'
            HostName         = $hostName
            Status           = $entry.Status
            CountsPulled     = $entry.CountsPulled
            DeliveriesPulled = $entry.DeliveriesPulled
            RowsRejected     = $entry.Rejected.Count
            ClockSkewSeconds = $skew
            DurationSeconds  = $entry.DurationSeconds
            Message          = $entry.Message
        }
    }

    if ($null -ne $fatal) {
        Write-Error -Message "Sync-PSBarData stopped unexpectedly: $($fatal.Exception.Message)" -ErrorAction Continue
    }
}
