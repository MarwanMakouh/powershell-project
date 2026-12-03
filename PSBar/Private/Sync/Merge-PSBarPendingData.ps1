function Merge-PSBarPendingData {
    <#
    .SYNOPSIS
        Saves the pending data of one endpoint in the central database.

    .DESCRIPTION
        Runs on the central host only. Takes the output of
        Export-PSBarPendingData of one endpoint and writes its stock counts
        (with their lines) and deliveries to the central database.

        First every row is checked, before anything is written:
          - the Id is a GUID, the times and the user are filled in
          - the LocationId exists centrally
          - every ProductId exists centrally (for a count: of every line)
          - every quantity is a whole number of 0 or more
        A row that fails a check is rejected as a whole: a count with one
        unknown product is refused with all its other lines. A rejected row
        is not confirmed, so it stays open on the endpoint and comes again
        with the next sync (for example after the product was added to the
        central catalog).

        Then all accepted rows are written in one transaction
        (Invoke-PSBarTransaction): either everything is saved, or nothing.
        INSERT OR IGNORE skips a row that is there already (same Id), so the
        same data can be merged again without creating duplicates.
        SyncedUtc gets the time of arrival on the central host.

        Returns one PSBar.MergeResult object with:
          AcceptedCountIds     every accepted count: new ones AND the ones
          AcceptedDeliveryIds  that were there already, because the endpoint
                               has to mark all of them as synchronized
          Rejected             one entry per refused row: Id, Type, Reason
          CountsInserted, CountsAlreadyPresent, DeliveriesInserted,
          DeliveriesAlreadyPresent, RowsRejected, ArrivedUtc

        A database error rolls back the transaction and is thrown again.

    .PARAMETER InputObject
        The PSBar.PendingData object of Export-PSBarPendingData (also the
        deserialized copy that comes back through remoting).

    .EXAMPLE
        $result = Merge-PSBarPendingData -InputObject $pending
        Invoke-Command -Session $session -ScriptBlock { param ($counts, $deliveries) Complete-PSBarSync -CountId $counts -DeliveryId $deliveries } -ArgumentList $result.AcceptedCountIds, $result.AcceptedDeliveryIds

        Saves the pending data of an endpoint centrally, then confirms the
        accepted rows on that endpoint.
    #>
    [CmdletBinding()]
    [OutputType('PSBar.MergeResult')]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$InputObject
    )

    Assert-PSBarHostRole -HostRole Central -Reason 'The data of the endpoints is merged into the central database.'

    $arrivedUtc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture)
    $source     = [string]$InputObject.HostName
    if ([string]::IsNullOrEmpty($source)) { $source = 'unknown host' }

    # --- What exists centrally ------------------------------------------------------------
    # Hashtable keys compare case-insensitively, like GUIDs should.
    $knownLocations = @{}
    $knownProducts  = @{}
    try {
        foreach ($row in @(Invoke-PSBarQuery -Query 'SELECT Id FROM Location;' -ErrorAction Stop)) { $knownLocations[[string]$row.Id] = $true }
        foreach ($row in @(Invoke-PSBarQuery -Query 'SELECT Id FROM Product;' -ErrorAction Stop)) { $knownProducts[[string]$row.Id] = $true }
    }
    catch {
        throw "Could not read the locations and products of the central database: $($_.Exception.Message)"
    }

    $rejected = New-Object -TypeName 'System.Collections.Generic.List[object]'
    $addRejected = {
        param ($id, $type, $reason)
        $rejected.Add([PSCustomObject]@{ Id = [string]$id; Type = $type; Reason = $reason })
    }
    # A GUID as lowercase text, the way PSBar stores it; $null when it is not one.
    $toGuidText = {
        param ($value)
        $parsed = [guid]::Empty
        if ([guid]::TryParse([string]$value, [ref]$parsed) -and ($parsed -ne [guid]::Empty)) { return $parsed.ToString() }
        return $null
    }
    # A whole number of 0 or more; $null when it is not one.
    $toQuantity = {
        param ($value)
        $number = 0
        if ([int]::TryParse([string]$value, [ref]$number) -and ($number -ge 0)) { return $number }
        return $null
    }

    # --- Check every count -----------------------------------------------------------------
    # INSERT OR IGNORE also skips a row that breaks a NOT NULL or CHECK rule,
    # without an error. Such a row would be reported as accepted and never
    # saved, so these rules are checked here, before the insert.
    $acceptedCounts = New-Object -TypeName 'System.Collections.Generic.List[object]'
    foreach ($count in @($InputObject.Counts | Where-Object { $null -ne $_ })) {
        $id = & $toGuidText $count.Id
        if ($null -eq $id) {
            & $addRejected $count.Id 'StockCount' "Invalid Id '$($count.Id)'."
            continue
        }
        $problems = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $locationId = & $toGuidText $count.LocationId
        if (($null -eq $locationId) -or -not $knownLocations.ContainsKey($locationId)) {
            $problems.Add("unknown location '$($count.LocationId)'")
        }
        if ([string]::IsNullOrWhiteSpace([string]$count.CountedUtc)) { $problems.Add('no CountedUtc') }
        if ([string]::IsNullOrWhiteSpace([string]$count.CountedBy)) { $problems.Add('no CountedBy') }

        $lines         = New-Object -TypeName 'System.Collections.Generic.List[object]'
        $unknown       = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $badQuantities = New-Object -TypeName 'System.Collections.Generic.List[string]'
        foreach ($line in @($count.Lines | Where-Object { $null -ne $_ })) {
            $productId = & $toGuidText $line.ProductId
            if (($null -eq $productId) -or -not $knownProducts.ContainsKey($productId)) {
                $unknown.Add([string]$line.ProductId)
                continue
            }
            $quantity = & $toQuantity $line.Quantity
            if ($null -eq $quantity) {
                $badQuantities.Add("$productId ('$($line.Quantity)')")
                continue
            }
            $lines.Add(@{ ProductId = $productId; Quantity = $quantity })
        }
        if ($unknown.Count -gt 0) { $problems.Add("unknown product(s): $($unknown -join ', ')") }
        if ($badQuantities.Count -gt 0) { $problems.Add("invalid quantity for $($badQuantities -join ', ')") }

        if ($problems.Count -gt 0) {
            & $addRejected $id 'StockCount' ("The whole count is refused: $($problems -join '; ').")
            continue
        }
        $acceptedCounts.Add(@{
                Id = $id; LocationId = $locationId; CountedUtc = [string]$count.CountedUtc
                CountedBy = [string]$count.CountedBy; Lines = $lines
            })
    }

    # --- Check every delivery -----------------------------------------------------------------
    $acceptedDeliveries = New-Object -TypeName 'System.Collections.Generic.List[object]'
    foreach ($delivery in @($InputObject.Deliveries | Where-Object { $null -ne $_ })) {
        $id = & $toGuidText $delivery.Id
        if ($null -eq $id) {
            & $addRejected $delivery.Id 'Delivery' "Invalid Id '$($delivery.Id)'."
            continue
        }
        $problems = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $locationId = & $toGuidText $delivery.LocationId
        if (($null -eq $locationId) -or -not $knownLocations.ContainsKey($locationId)) {
            $problems.Add("unknown location '$($delivery.LocationId)'")
        }
        $productId = & $toGuidText $delivery.ProductId
        if (($null -eq $productId) -or -not $knownProducts.ContainsKey($productId)) {
            $problems.Add("unknown product '$($delivery.ProductId)'")
        }
        $quantity = & $toQuantity $delivery.Quantity
        if ($null -eq $quantity) { $problems.Add("invalid quantity '$($delivery.Quantity)'") }
        if ([string]::IsNullOrWhiteSpace([string]$delivery.DeliveredUtc)) { $problems.Add('no DeliveredUtc') }
        if ([string]::IsNullOrWhiteSpace([string]$delivery.RegisteredBy)) { $problems.Add('no RegisteredBy') }

        if ($problems.Count -gt 0) {
            & $addRejected $id 'Delivery' ("Refused: $($problems -join '; ').")
            continue
        }
        $acceptedDeliveries.Add(@{
                Id = $id; LocationId = $locationId; ProductId = $productId; Quantity = $quantity
                DeliveredUtc = [string]$delivery.DeliveredUtc; RegisteredBy = [string]$delivery.RegisteredBy
            })
    }

    # --- Write, all or nothing ---------------------------------------------------------------
    # changes() after INSERT OR IGNORE: 1 for a new row, 0 for a row that was there.
    try {
        $written = Invoke-PSBarTransaction -ScriptBlock {
            param ($connection)
            $countsInserted = 0
            foreach ($count in $acceptedCounts) {
                $countsInserted += [int](Invoke-PSBarQuery -SQLiteConnection $connection -As NonQuery -SqlParameters @{
                        Id = $count.Id; LocationId = $count.LocationId; CountedUtc = $count.CountedUtc
                        CountedBy = $count.CountedBy; SyncedUtc = $arrivedUtc
                    } -Query 'INSERT OR IGNORE INTO StockCount (Id, LocationId, CountedUtc, CountedBy, SyncedUtc) VALUES (@Id, @LocationId, @CountedUtc, @CountedBy, @SyncedUtc);')
                foreach ($line in $count.Lines) {
                    $null = Invoke-PSBarQuery -SQLiteConnection $connection -As NonQuery -SqlParameters @{
                        CountId = $count.Id; ProductId = $line.ProductId; Quantity = $line.Quantity
                    } -Query 'INSERT OR IGNORE INTO StockCountLine (CountId, ProductId, Quantity) VALUES (@CountId, @ProductId, @Quantity);'
                }
            }
            $deliveriesInserted = 0
            foreach ($delivery in $acceptedDeliveries) {
                $deliveriesInserted += [int](Invoke-PSBarQuery -SQLiteConnection $connection -As NonQuery -SqlParameters @{
                        Id = $delivery.Id; LocationId = $delivery.LocationId; ProductId = $delivery.ProductId
                        Quantity = $delivery.Quantity; DeliveredUtc = $delivery.DeliveredUtc
                        RegisteredBy = $delivery.RegisteredBy; SyncedUtc = $arrivedUtc
                    } -Query 'INSERT OR IGNORE INTO Delivery (Id, LocationId, ProductId, Quantity, DeliveredUtc, RegisteredBy, SyncedUtc) VALUES (@Id, @LocationId, @ProductId, @Quantity, @DeliveredUtc, @RegisteredBy, @SyncedUtc);')
            }
            @{ Counts = $countsInserted; Deliveries = $deliveriesInserted }
        }
    }
    catch {
        throw "Merging the data of $source failed; nothing was saved. $($_.Exception.Message)"
    }

    $result = [PSCustomObject]@{
        PSTypeName               = 'PSBar.MergeResult'
        AcceptedCountIds         = [string[]]@($acceptedCounts | ForEach-Object { $_.Id })
        AcceptedDeliveryIds      = [string[]]@($acceptedDeliveries | ForEach-Object { $_.Id })
        Rejected                 = $rejected.ToArray()
        CountsInserted           = [int]$written.Counts
        CountsAlreadyPresent     = $acceptedCounts.Count - [int]$written.Counts
        DeliveriesInserted       = [int]$written.Deliveries
        DeliveriesAlreadyPresent = $acceptedDeliveries.Count - [int]$written.Deliveries
        RowsRejected             = $rejected.Count
        ArrivedUtc               = $arrivedUtc
    }

    Write-PSBarLog -Message ("Merge-PSBarPendingData ${source}: $($result.CountsInserted) new and $($result.CountsAlreadyPresent) known count(s), " +
                             "$($result.DeliveriesInserted) new and $($result.DeliveriesAlreadyPresent) known delivery(ies), $($result.RowsRejected) rejected.") -Level Info
    foreach ($entry in $result.Rejected) {
        Write-PSBarLog -Message "Merge-PSBarPendingData ${source}: rejected $($entry.Type) $($entry.Id). $($entry.Reason)" -Level Warning
    }
    $result
}
