function Export-PSBarPendingData {
    <#
    .SYNOPSIS
        Returns the stock counts and deliveries of this endpoint that are not
        synchronized yet.

    .DESCRIPTION
        Runs on an endpoint (bar location) and needs the Manager role. The
        central host calls it through Invoke-Command during a sync; a manager
        can also run it locally to see what still has to be synchronized.

        Returns one PSBar.PendingData object with:
          LocationId  the LocationId of this endpoint (configuration)
          HostName    the computer name of this endpoint
          UtcNow      the UTC time of this endpoint, taken at the end, so the
                      central host can measure the clock difference
          Counts      the stock counts where SyncedUtc is empty, each with
                      its lines (ProductId, Quantity) in Lines
          Deliveries  the deliveries where SyncedUtc is empty
          HasMore     $true when there are more rows than -BatchSize

        At most -BatchSize rows are returned: counts and deliveries together,
        oldest first (CountedUtc or DeliveredUtc, then Id). A backlog is so
        caught up in the order in which it happened. A count always comes
        with all its lines; a line is not counted as a row.

        It changes nothing: SyncedUtc is only filled in by Complete-PSBarSync,
        after the central host has confirmed which rows it saved.

    .PARAMETER BatchSize
        Maximum number of rows (counts plus deliveries), 1 to 10000. Default:
        SyncBatchSize from the configuration.

    .EXAMPLE
        $pending = Export-PSBarPendingData
        $pending.Counts.Count; $pending.Deliveries.Count; $pending.HasMore

        Shows how many counts and deliveries this bar location still has to
        synchronize, and whether there are more than one batch.

    .EXAMPLE
        (Export-PSBarPendingData -BatchSize 10).Deliveries | Format-Table DeliveredUtc, ProductId, Quantity

        Shows the ten oldest deliveries that are not synchronized yet.

    .NOTES
        Role:     Manager.
        Runs on:  A bar location.
        Changes:  Nothing, it only reads.

    .LINK
        about_PSBar
    #>
    [CmdletBinding()]
    [OutputType('PSBar.PendingData')]
    param (
        [ValidateRange(1, 10000)]
        [int]$BatchSize
    )

    Assert-PSBarHostRole -HostRole Endpoint -Reason 'Only an endpoint has data that waits for the central host.'
    Assert-PSBarPermission -Role Manager

    $config = Get-PSBarConfig -ErrorAction Stop
    if (-not $PSBoundParameters.ContainsKey('BatchSize')) {
        $BatchSize = [int]$config.SyncBatchSize
    }

    # One row more than the batch per kind: when, after merging both kinds,
    # more than BatchSize rows are left, there is more to come.
    $limit = $BatchSize + 1
    try {
        $countRows = @(Invoke-PSBarQuery -ErrorAction Stop -SqlParameters @{ Limit = $limit } -Query @'
SELECT Id, LocationId, CountedUtc, CountedBy
  FROM StockCount
 WHERE SyncedUtc IS NULL
 ORDER BY CountedUtc, Id
 LIMIT @Limit;
'@)
        $deliveryRows = @(Invoke-PSBarQuery -ErrorAction Stop -SqlParameters @{ Limit = $limit } -Query @'
SELECT Id, LocationId, ProductId, Quantity, DeliveredUtc, RegisteredBy
  FROM Delivery
 WHERE SyncedUtc IS NULL
 ORDER BY DeliveredUtc, Id
 LIMIT @Limit;
'@)
    }
    catch {
        throw "Could not read the data that waits for synchronization: $($_.Exception.Message)"
    }

    # --- Oldest first over both kinds ---------------------------------------------------
    # The times are ISO 8601 in UTC with the same layout, so text order is time order.
    $all = New-Object -TypeName 'System.Collections.Generic.List[object]'
    foreach ($row in $countRows) {
        $all.Add([PSCustomObject]@{ Kind = 'Count'; Time = [string]$row.CountedUtc; Id = [string]$row.Id; Row = $row })
    }
    foreach ($row in $deliveryRows) {
        $all.Add([PSCustomObject]@{ Kind = 'Delivery'; Time = [string]$row.DeliveredUtc; Id = [string]$row.Id; Row = $row })
    }
    $ordered  = @($all | Sort-Object -Property Time, Id)
    $hasMore  = ($ordered.Count -gt $BatchSize)
    $selected = @($ordered | Select-Object -First $BatchSize)

    $selectedCounts     = @($selected | Where-Object { $_.Kind -eq 'Count' })
    $selectedDeliveries = @($selected | Where-Object { $_.Kind -eq 'Delivery' })

    # --- The lines of the selected counts -------------------------------------------------
    # The selected counts are always the oldest ones (a prefix of the order
    # above), so the same ORDER BY with LIMIT finds exactly these counts. That
    # keeps the query fixed, whatever the number of counts.
    $linesByCount = @{}
    if ($selectedCounts.Count -gt 0) {
        try {
            $lineRows = @(Invoke-PSBarQuery -ErrorAction Stop -SqlParameters @{ CountLimit = $selectedCounts.Count } -Query @'
SELECT l.CountId, l.ProductId, l.Quantity
  FROM StockCountLine l
 WHERE l.CountId IN (SELECT Id
                       FROM StockCount
                      WHERE SyncedUtc IS NULL
                      ORDER BY CountedUtc, Id
                      LIMIT @CountLimit)
 ORDER BY l.CountId, l.ProductId;
'@)
        }
        catch {
            throw "Could not read the lines of the stock counts: $($_.Exception.Message)"
        }
        foreach ($line in $lineRows) {
            $countId = [string]$line.CountId
            if (-not $linesByCount.ContainsKey($countId)) {
                $linesByCount[$countId] = New-Object -TypeName 'System.Collections.Generic.List[object]'
            }
            $linesByCount[$countId].Add([PSCustomObject]@{
                    ProductId = [string]$line.ProductId
                    Quantity  = [int]$line.Quantity
                })
        }
    }

    # Note for remote callers: Lines is two levels deep, deeper than remoting
    # serializes by default, so a caller over Invoke-Command must serialize
    # the result with more depth itself (Sync-PSBarData does).
    $counts = @(foreach ($item in $selectedCounts) {
            $lines = @()
            if ($linesByCount.ContainsKey($item.Id)) { $lines = $linesByCount[$item.Id].ToArray() }
            [PSCustomObject]@{
                Id         = $item.Id
                LocationId = [string]$item.Row.LocationId
                CountedUtc = [string]$item.Row.CountedUtc
                CountedBy  = [string]$item.Row.CountedBy
                Lines      = $lines
            }
        })
    $deliveries = @(foreach ($item in $selectedDeliveries) {
            [PSCustomObject]@{
                Id           = $item.Id
                LocationId   = [string]$item.Row.LocationId
                ProductId    = [string]$item.Row.ProductId
                Quantity     = [int]$item.Row.Quantity
                DeliveredUtc = [string]$item.Row.DeliveredUtc
                RegisteredBy = [string]$item.Row.RegisteredBy
            }
        })

    Write-PSBarLog -Message "Export-PSBarPendingData: $($counts.Count) count(s) and $($deliveries.Count) delivery(ies) pending in this batch; more: $hasMore." -Level Debug

    # The time of this host as the very last step, for the clock difference.
    [PSCustomObject]@{
        PSTypeName = 'PSBar.PendingData'
        LocationId = [string]$config.LocationId
        HostName   = $env:COMPUTERNAME
        UtcNow     = [DateTime]::UtcNow.ToString('o', [Globalization.CultureInfo]::InvariantCulture)
        Counts     = $counts
        Deliveries = $deliveries
        HasMore    = $hasMore
    }
}
