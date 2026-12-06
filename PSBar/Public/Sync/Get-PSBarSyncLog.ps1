function Get-PSBarSyncLog {
    <#
    .SYNOPSIS
        Returns the synchronization history from the central database.

    .DESCRIPTION
        Runs on the central host and needs the Manager role; it only reads.
        Returns the rows of the SyncLog table: one row per sync run with a bar
        location, oldest first. The filters can be combined:

          -Location  only the runs of the matching locations
          -Status    only the runs with this status
          -Since     only the runs that started at or after this time
          -Last      only the newest N runs that match the other filters

        Returns PSBar.SyncLogEntry objects with Id, Location, LocationId,
        StartedUtc, EndedUtc, Status, RowsPulled, CountsPulled,
        DeliveriesPulled, RowsRejected, ClockSkewSec and Message. By default
        a table shows StartedUtc, Location, Status, CountsPulled,
        DeliveriesPulled, RowsRejected and ClockSkewSec; use Format-List * or
        Select-Object to see the other properties.

        The central database needs schema version 4 or higher. An older
        database is brought up to date with Initialize-PSBarDatabase.

    .PARAMETER Location
        Name of a location, wildcards allowed, for example 'Caf*'.

    .PARAMETER Last
        Returns only the newest N runs (1-100000), still oldest first.

    .PARAMETER Status
        Returns only the runs with this status: Running, Synced,
        NothingToSync, PartiallySynced, PendingConfirmation, Unreachable or
        Failed (see Sync-PSBarData).

    .PARAMETER Since
        Returns only the runs that started at or after this time. It is
        converted to UTC first; a time without a time zone is read as local
        time, so -Since (Get-Date).AddDays(-1) means the last 24 hours.

    .EXAMPLE
        Get-PSBarSyncLog -Last 20

        Shows the 20 most recent sync runs of all bar locations.

    .EXAMPLE
        Get-PSBarSyncLog -Location 'Cafetaria' -Status Failed -Since (Get-Date).AddDays(-7) | Format-List StartedUtc, Message

        Shows why the sync runs of the cafetaria failed in the last week.

    .NOTES
        Role:     Manager.
        Runs on:  The central host.
        Changes:  Nothing, it only reads.

    .LINK
        about_PSBar
    #>
    [CmdletBinding()]
    [OutputType('PSBar.SyncLogEntry')]
    param (
        [ValidateNotNullOrEmpty()]
        [SupportsWildcards()]
        [string]$Location,

        [ValidateRange(1, 100000)]
        [int]$Last,

        [ValidateSet('Running', 'Synced', 'NothingToSync', 'PartiallySynced', 'PendingConfirmation', 'Unreachable', 'Failed')]
        [string]$Status,

        [datetime]$Since
    )

    Assert-PSBarHostRole -HostRole Central -Reason 'The sync history is kept in the central database.'
    Assert-PSBarPermission -Role Manager

    # --- The filters --------------------------------------------------------------------
    # Only fixed SQL text and parameter names are put together here; every
    # value goes in as a parameter.
    $conditions = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $parameters = @{}

    if ($PSBoundParameters.ContainsKey('Location')) {
        # Wildcards are matched in PowerShell (-like), the same way as in
        # Get-PSBarStock; the query gets the Ids of the matching locations.
        try {
            $allLocations = @(Invoke-PSBarQuery -Query 'SELECT Id, Name FROM Location ORDER BY Name;' -ErrorAction Stop)
        }
        catch {
            throw "Could not read the locations from the central database: $($_.Exception.Message)"
        }
        $matching = @($allLocations | Where-Object { $_.Name -like $Location })
        if ($matching.Count -eq 0) {
            Write-Warning "No location matches '$Location'."
            return
        }
        $names = New-Object -TypeName 'System.Collections.Generic.List[string]'
        for ($i = 0; $i -lt $matching.Count; $i++) {
            $names.Add("@Location$i")
            $parameters["Location$i"] = [string]$matching[$i].Id
        }
        $conditions.Add("s.LocationId IN ($($names -join ', '))")
    }

    if ($PSBoundParameters.ContainsKey('Status')) {
        $conditions.Add('s.Status = @Status')
        $parameters['Status'] = $Status
    }

    if ($PSBoundParameters.ContainsKey('Since')) {
        # The stored times are ISO 8601 in UTC with the same layout, so a
        # text comparison is a time comparison.
        $conditions.Add('s.StartedUtc >= @Since')
        $parameters['Since'] = $Since.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture)
    }

    # LIMIT -1 means no limit in SQLite, so one query covers both cases. The
    # newest N are taken first, then put back in time order.
    $parameters['Last'] = -1
    if ($PSBoundParameters.ContainsKey('Last')) {
        $parameters['Last'] = $Last
    }

    $where = ''
    if ($conditions.Count -gt 0) {
        $where = 'WHERE ' + ($conditions -join ' AND ')
    }

    $query = @"
SELECT * FROM (
    SELECT s.Id, s.LocationId, l.Name AS LocationName, s.StartedUtc, s.EndedUtc, s.Status,
           s.RowsPulled, s.CountsPulled, s.DeliveriesPulled, s.RowsRejected, s.ClockSkewSec, s.Message
      FROM SyncLog s
      JOIN Location l ON l.Id = s.LocationId
    $where
     ORDER BY s.StartedUtc DESC, s.Id DESC
     LIMIT @Last
)
ORDER BY StartedUtc, Id;
"@

    try {
        $rows = @(Invoke-PSBarQuery -Query $query -SqlParameters $parameters -ErrorAction Stop)
    }
    catch {
        $message = $_.Exception.Message
        if ($message -match 'no such column') {
            $message += ' The central database has an older schema; run Initialize-PSBarDatabase to bring it up to date.'
        }
        throw "Could not read the sync history: $message"
    }

    # A NULL column arrives as $null or as DBNull, depending on the provider.
    $toInt = {
        param ($value)
        if (($null -eq $value) -or ($value -is [DBNull])) { return $null }
        [int]$value
    }
    $toText = {
        param ($value)
        if (($null -eq $value) -or ($value -is [DBNull])) { return $null }
        [string]$value
    }

    foreach ($row in $rows) {
        [PSCustomObject]@{
            PSTypeName       = 'PSBar.SyncLogEntry'
            Id               = [string]$row.Id
            Location         = [string]$row.LocationName
            LocationId       = [string]$row.LocationId
            StartedUtc       = [string]$row.StartedUtc
            EndedUtc         = (& $toText $row.EndedUtc)
            Status           = [string]$row.Status
            RowsPulled       = [int]$row.RowsPulled
            CountsPulled     = [int]$row.CountsPulled
            DeliveriesPulled = [int]$row.DeliveriesPulled
            RowsRejected     = [int]$row.RowsRejected
            ClockSkewSec     = (& $toInt $row.ClockSkewSec)
            Message          = (& $toText $row.Message)
        }
    }
}
