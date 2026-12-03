function Measure-PSBarConsumptionInterval {
    <#
    .SYNOPSIS
        Computes the consumption of one product between two stock counts.

    .DESCRIPTION
        A pure calculation: no database, no configuration, no log. It takes
        two successive counts of one product at one location (quantity and
        time) and the deliveries of that product at that location, and
        returns what was consumed in between:

          consumed = previous quantity + delivered in between - current quantity

        A delivery counts when it falls after the previous count and at or
        before the current count: (PreviousUtc, CurrentUtc]. A delivery at
        exactly the time of the previous count was already on the shelf when
        that count was made; one at exactly the time of the current count was
        counted with it. Other deliveries may be passed in; they are skipped.

        A negative consumption is impossible (more stock appeared than was
        delivered): a forgotten delivery, a counting error or a delivery
        registered after the count. Such an interval is returned with
        IsAnomaly $true and an empty PerDay, so it can be reported, but must
        not be used as a consumption.

        Counts less than 1 hour apart give no interval at all (nothing is
        returned): the time is too short to say anything about a consumption
        per day, and a small counting difference would become a huge rate.
        The same goes for a current count that is not after the previous one.

        Returns one object with FromUtc and ToUtc (ISO 8601 in UTC), Days
        (rounded to 2 decimals), Consumed, PerDay (rounded to 2 decimals;
        empty for an anomaly) and IsAnomaly.

    .PARAMETER PreviousQuantity
        Quantity of the product in the previous count (0 or more).

    .PARAMETER PreviousUtc
        Time of the previous count. A time that is not UTC is converted to
        UTC first.

    .PARAMETER CurrentQuantity
        Quantity of the product in the current count (0 or more).

    .PARAMETER CurrentUtc
        Time of the current count. A time that is not UTC is converted to UTC
        first.

    .PARAMETER Delivery
        Deliveries of this product at this location: objects with Quantity
        (0 or more) and DeliveredUtc (a DateTime, or ISO 8601 text read as
        UTC). May be empty.

    .EXAMPLE
        $from = [DateTime]::new(2026, 12, 1, 10, 0, 0, 'Utc')
        $delivery = [PSCustomObject]@{ Quantity = 24; DeliveredUtc = $from.AddDays(1) }
        Measure-PSBarConsumptionInterval -PreviousQuantity 30 -PreviousUtc $from -CurrentQuantity 40 -CurrentUtc $from.AddDays(2) -Delivery $delivery

        Returns Consumed 14 (30 + 24 - 40), Days 2 and PerDay 7.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateRange(0, 2147483647)]
        [int]$PreviousQuantity,

        [Parameter(Mandatory = $true)]
        [datetime]$PreviousUtc,

        [Parameter(Mandatory = $true)]
        [ValidateRange(0, 2147483647)]
        [int]$CurrentQuantity,

        [Parameter(Mandatory = $true)]
        [datetime]$CurrentUtc,

        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]]$Delivery = @()
    )

    $culture   = [Globalization.CultureInfo]::InvariantCulture
    $isoFormat = 'yyyy-MM-ddTHH:mm:ssZ'

    # A DateTime in UTC; text is read as ISO 8601 in UTC, the way PSBar stores times.
    $toUtc = {
        param ($value)
        if ($value -is [datetime]) {
            if ($value.Kind -eq [DateTimeKind]::Utc) { return $value }
            return $value.ToUniversalTime()
        }
        [DateTime]::Parse([string]$value, $culture, [Globalization.DateTimeStyles]'AdjustToUniversal, AssumeUniversal')
    }

    $from = & $toUtc $PreviousUtc
    $to   = & $toUtc $CurrentUtc
    $span = $to - $from
    if ($span.TotalHours -lt 1) {
        Write-Verbose "No interval: the counts at $($from.ToString($isoFormat, $culture)) and $($to.ToString($isoFormat, $culture)) are less than 1 hour apart."
        return
    }

    # Only the deliveries in (from, to].
    $delivered = 0
    foreach ($item in @($Delivery | Where-Object { $null -ne $_ })) {
        $quantity = 0
        if (-not [int]::TryParse([string]$item.Quantity, [ref]$quantity) -or ($quantity -lt 0)) {
            throw "Invalid delivery quantity '$($item.Quantity)': it must be a whole number of 0 or more."
        }
        try {
            $deliveredUtc = & $toUtc $item.DeliveredUtc
        }
        catch {
            throw "Invalid delivery time '$($item.DeliveredUtc)': $($_.Exception.Message)"
        }
        if (($deliveredUtc -gt $from) -and ($deliveredUtc -le $to)) {
            $delivered += $quantity
        }
    }

    $consumed  = $PreviousQuantity + $delivered - $CurrentQuantity
    $isAnomaly = $consumed -lt 0
    $perDay    = $null
    if (-not $isAnomaly) {
        $perDay = [math]::Round($consumed / $span.TotalDays, 2)
    }

    [PSCustomObject]@{
        FromUtc   = $from.ToString($isoFormat, $culture)
        ToUtc     = $to.ToString($isoFormat, $culture)
        Days      = [math]::Round($span.TotalDays, 2)
        Consumed  = $consumed
        PerDay    = $perDay
        IsAnomaly = $isAnomaly
    }
}
