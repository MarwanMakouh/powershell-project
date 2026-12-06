function Get-PSBarConsumption {
    <#
    .SYNOPSIS
        Returns the consumption per product, computed from the stock counts.

    .DESCRIPTION
        On an endpoint: the consumption of this location. On the central
        host: of the locations in -Location (one, several, or every location
        when -Location is omitted), from the synchronized data.

        Only the counts of the last -Days days are used. Every two successive
        counts of a location form an interval. Per product in both counts,
        Measure-PSBarConsumptionInterval computes:

          consumed = previous count + deliveries in between - current count

        with the deliveries after the previous count and at or before the
        current count. Rules:
          - a product that is missing in one of the two counts gives no
            interval for that pair of counts: missing is unknown, not 0
          - counts less than 1 hour apart give no interval
          - a negative consumption is an anomaly (a forgotten delivery or a
            counting error). It is logged as a Warning with the product, the
            location and the interval, and left out of TotalConsumed,
            DaysCovered and AvgPerDay

        By default returns one PSBar.Consumption object per product and
        location that has at least one interval: Location, Product,
        Intervals (all intervals, anomalies included), AnomalyCount,
        TotalConsumed, DaysCovered and AvgPerDay (TotalConsumed divided by
        DaysCovered, both without the anomalies; empty when every interval
        is an anomaly). LocationId and ProductId are there too.

        With -Detailed returns one PSBar.ConsumptionInterval object per
        interval instead: Location, Product, FromUtc, ToUtc, Days, Consumed,
        PerDay (empty for an anomaly) and IsAnomaly.

        Needs the role Teller; it only reads.

    .PARAMETER Location
        Central host only: names of the locations, wildcards allowed, for
        example 'Caf*'. Omitted: every location.

    .PARAMETER Product
        Names of the products, wildcards allowed, for example '*cola*'.
        Omitted: every product.

    .PARAMETER Days
        Window back in time, in days (1-3650). Only counts made in this
        window are used. Default: 28.

    .PARAMETER Detailed
        Return one object per interval instead of one per product.

    .EXAMPLE
        Get-PSBarConsumption

        On an endpoint: the average consumption per day of every product of
        this location over the last 4 weeks.

    .EXAMPLE
        Get-PSBarConsumption -Location 'Cafetaria', 'Afdelingsbar' -Product '*Leffe*' -Days 56 -Detailed

        On the central host: every interval of the Leffe products of two
        locations over the last 8 weeks.

    .EXAMPLE
        Get-PSBarConsumption | Where-Object AnomalyCount -gt 0

        Shows the products with counts that do not add up.

    .NOTES
        Role:     Teller.
        Runs on:  The central host or a bar location.
        Changes:  Nothing, it only reads.

        At least two counts in the window are needed for an interval.
        Counting once a week or more gives a usable average.

    .LINK
        about_PSBar
    #>
    [CmdletBinding()]
    [OutputType('PSBar.Consumption', 'PSBar.ConsumptionInterval')]
    param (
        [ValidateNotNullOrEmpty()]
        [SupportsWildcards()]
        [string[]]$Location,

        [ValidateNotNullOrEmpty()]
        [SupportsWildcards()]
        [string[]]$Product,

        [ValidateRange(1, 3650)]
        [int]$Days = 28,

        [switch]$Detailed
    )

    Assert-PSBarPermission -Role Teller
    $config = Get-PSBarConfig -ErrorAction Stop

    $culture   = [Globalization.CultureInfo]::InvariantCulture
    $isoFormat = 'yyyy-MM-ddTHH:mm:ssZ'
    $utcStyles = [Globalization.DateTimeStyles]'AdjustToUniversal, AssumeUniversal'
    $sinceUtc  = [DateTime]::UtcNow.AddDays(-$Days).ToString($isoFormat, $culture)

    # --- Which locations -------------------------------------------------------------------
    if ($config.HostRole -eq 'Endpoint') {
        if ($PSBoundParameters.ContainsKey('Location')) {
            throw '-Location can only be used on the central host. An endpoint only has its own counts.'
        }
        $locations = @([PSCustomObject]@{ Id = [string]$config.LocationId; Name = [string]$config.LocationName })
    }
    else {
        try {
            $locations = @(Invoke-PSBarQuery -Query 'SELECT Id, Name FROM Location ORDER BY Name;' -ErrorAction Stop)
        }
        catch {
            throw "Could not read the locations: $($_.Exception.Message)"
        }
        if ($PSBoundParameters.ContainsKey('Location')) {
            # Wildcards are matched in PowerShell, as in Get-PSBarStock.
            $locations = @($locations | Where-Object {
                    $name = [string]$_.Name
                    @($Location | Where-Object { $name -like $_ }).Count -gt 0
                })
            if ($locations.Count -eq 0) {
                Write-Warning "No location matches '$($Location -join "', '")'."
                return
            }
        }
    }

    $filterProducts = $PSBoundParameters.ContainsKey('Product')

    $results = New-Object -TypeName 'System.Collections.Generic.List[object]'
    foreach ($site in $locations) {
        $locationId   = [string]$site.Id
        $locationName = [string]$site.Name

        # --- The counts in the window, oldest first, with their lines ---
        try {
            $countRows = @(Invoke-PSBarQuery -ErrorAction Stop -SqlParameters @{ LocationId = $locationId; Since = $sinceUtc } -Query @'
SELECT Id, CountedUtc FROM StockCount
 WHERE LocationId = @LocationId AND CountedUtc >= @Since
 ORDER BY CountedUtc, Id;
'@)
            if ($countRows.Count -lt 2) {
                Write-Verbose "${locationName}: $($countRows.Count) count(s) in the last $Days day(s), so no interval."
                continue
            }
            $lineRows = @(Invoke-PSBarQuery -ErrorAction Stop -SqlParameters @{ LocationId = $locationId; Since = $sinceUtc } -Query @'
SELECT l.CountId, l.ProductId, l.Quantity, p.Name AS ProductName
  FROM StockCountLine l
  JOIN StockCount c ON c.Id = l.CountId
  JOIN Product p ON p.Id = l.ProductId
 WHERE c.LocationId = @LocationId AND c.CountedUtc >= @Since;
'@)
            # Deliveries after the first and up to the last count of the window.
            $deliveryRows = @(Invoke-PSBarQuery -ErrorAction Stop -Query @'
SELECT ProductId, Quantity, DeliveredUtc FROM Delivery
 WHERE LocationId = @LocationId AND DeliveredUtc > @FromUtc AND DeliveredUtc <= @ToUtc;
'@ -SqlParameters @{
                    LocationId = $locationId
                    FromUtc    = [string]$countRows[0].CountedUtc
                    ToUtc      = [string]$countRows[$countRows.Count - 1].CountedUtc
                })
        }
        catch {
            Write-Error -Message "Could not read the counts and deliveries of ${locationName}: $($_.Exception.Message)" -ErrorAction Continue
            continue
        }

        # Per count: ProductId -> quantity. Per product: its name and deliveries.
        $quantities = @{}
        $names      = @{}
        foreach ($line in $lineRows) {
            $countId = [string]$line.CountId
            if (-not $quantities.ContainsKey($countId)) { $quantities[$countId] = @{} }
            $quantities[$countId][[string]$line.ProductId] = [int]$line.Quantity
            $names[[string]$line.ProductId] = [string]$line.ProductName
        }
        $deliveries = @{}
        foreach ($row in $deliveryRows) {
            $productId = [string]$row.ProductId
            if (-not $deliveries.ContainsKey($productId)) {
                $deliveries[$productId] = New-Object -TypeName 'System.Collections.Generic.List[object]'
            }
            $deliveries[$productId].Add([PSCustomObject]@{
                    Quantity     = [int]$row.Quantity
                    DeliveredUtc = [DateTime]::Parse([string]$row.DeliveredUtc, $culture, $utcStyles)
                })
        }

        # --- Every pair of successive counts ---
        $intervals = @{}   # ProductId -> list of intervals
        for ($i = 1; $i -lt $countRows.Count; $i++) {
            $previous = $countRows[$i - 1]
            $current  = $countRows[$i]
            $previousLines = $quantities[[string]$previous.Id]
            $currentLines  = $quantities[[string]$current.Id]
            if (($null -eq $previousLines) -or ($null -eq $currentLines)) { continue }

            foreach ($productId in @($currentLines.Keys)) {
                # Missing in the previous count: unknown, so no interval.
                if (-not $previousLines.ContainsKey($productId)) { continue }
                $productName = $names[$productId]
                if ($filterProducts -and (@($Product | Where-Object { $productName -like $_ }).Count -eq 0)) { continue }

                $productDeliveries = @()
                if ($deliveries.ContainsKey($productId)) { $productDeliveries = $deliveries[$productId].ToArray() }
                $measured = Measure-PSBarConsumptionInterval -PreviousQuantity $previousLines[$productId] `
                    -PreviousUtc ([DateTime]::Parse([string]$previous.CountedUtc, $culture, $utcStyles)) `
                    -CurrentQuantity $currentLines[$productId] `
                    -CurrentUtc ([DateTime]::Parse([string]$current.CountedUtc, $culture, $utcStyles)) `
                    -Delivery $productDeliveries
                if ($null -eq $measured) { continue }

                if ($measured.IsAnomaly) {
                    Write-PSBarLog -Level Warning -Message ("Consumption anomaly: product '$productName' at location '$locationName', " +
                        "interval $($measured.FromUtc) to $($measured.ToUtc): consumption $($measured.Consumed) " +
                        "(previous count $($previousLines[$productId]), current count $($currentLines[$productId])). " +
                        'Check for a delivery that was not registered or a counting error.')
                }
                if (-not $intervals.ContainsKey($productId)) {
                    $intervals[$productId] = New-Object -TypeName 'System.Collections.Generic.List[object]'
                }
                $intervals[$productId].Add($measured)
            }
        }

        # --- One object per interval, or one per product ---
        foreach ($productId in @($intervals.Keys | Sort-Object -Property { $names[$_] })) {
            $productName = $names[$productId]
            $list = $intervals[$productId]
            if ($Detailed) {
                foreach ($interval in $list) {
                    $results.Add([PSCustomObject]@{
                            PSTypeName = 'PSBar.ConsumptionInterval'
                            Location   = $locationName
                            Product    = $productName
                            FromUtc    = $interval.FromUtc
                            ToUtc      = $interval.ToUtc
                            Days       = $interval.Days
                            Consumed   = $interval.Consumed
                            PerDay     = $interval.PerDay
                            IsAnomaly  = $interval.IsAnomaly
                            LocationId = $locationId
                            ProductId  = $productId
                        })
                }
                continue
            }

            $valid   = @($list | Where-Object { -not $_.IsAnomaly })
            $total   = 0
            $covered = 0.0
            foreach ($interval in $valid) {
                $total   += [int]$interval.Consumed
                $covered += [double]$interval.Days
            }
            $average = $null
            if ($covered -gt 0) { $average = [math]::Round($total / $covered, 2) }
            $results.Add([PSCustomObject]@{
                    PSTypeName    = 'PSBar.Consumption'
                    Location      = $locationName
                    Product       = $productName
                    Intervals     = $list.Count
                    AnomalyCount  = $list.Count - $valid.Count
                    TotalConsumed = $total
                    DaysCovered   = [math]::Round($covered, 2)
                    AvgPerDay     = $average
                    LocationId    = $locationId
                    ProductId     = $productId
                })
        }
    }

    if ($filterProducts -and ($results.Count -eq 0)) {
        Write-Warning "No consumption found for product '$($Product -join "', '")' in the last $Days day(s)."
    }
    $results
}
