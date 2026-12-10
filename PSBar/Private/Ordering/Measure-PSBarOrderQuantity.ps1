function Measure-PSBarOrderQuantity {
    <#
    .SYNOPSIS
        Computes how much of one product to order for one location.

    .DESCRIPTION
        A pure calculation: no database, no configuration, no log. The same
        input always gives the same output.

        With consumption data (AvgPerDay filled in):

          target stock = AvgPerDay x (LeadTimeDays + ReviewDays) + MinStock
          needed       = target stock - CurrentStock

        The stock has to last until the next delivery after this one: the
        lead time of this order plus the time until the next order (the
        review period). MinStock is the safety stock on top. The target is
        rounded up to a whole unit. When needed is 0 or less nothing is
        ordered (Reason 'Sufficient'). Otherwise needed is rounded up to a
        whole number of packs: an order of 1 still gives one full pack.
        Reason is 'BelowMinimum' when the current stock is already under
        MinStock (urgent), and 'Consumption' otherwise.

        Without consumption data (AvgPerDay empty): there is no rate to plan
        with, so only the minimum is guarded. When CurrentStock is under
        MinStock, it orders up to MinStock, rounded up to whole packs.
        Reason is 'NoHistory', also when nothing is ordered, so the
        proposal shows that this product has no consumption data yet.

        With -ExpectedConsumption (version 1.1.0): the consumption until the
        next delivery is not AvgPerDay x (LeadTimeDays + ReviewDays), but the
        expected consumption of Get-PSBarForecast, which counts the planned
        activities:

          target stock = ExpectedConsumption + MinStock

        When that orders more packs than AvgPerDay x the days would, Reason
        is 'Activity' (unless the stock is already under MinStock: then
        'BelowMinimum' stays, because that is the more urgent reason).
        Without -ExpectedConsumption nothing changes.

        Returns one object with TargetStock, Needed (0 or more), Packs,
        OrderQuantity (Packs x PackSize) and Reason.

    .PARAMETER AvgPerDay
        Average consumption per day (0 or more), from Get-PSBarConsumption.
        Empty when there is no consumption data.

    .PARAMETER LeadTimeDays
        Days between ordering and delivery, from the supplier (0 or more).

    .PARAMETER ReviewDays
        Days between two orders with this supplier (1 or more).

    .PARAMETER MinStock
        Safety stock of the product (0 or more).

    .PARAMETER CurrentStock
        Current stock at the location (0 or more), from Get-PSBarStock.

    .PARAMETER PackSize
        Number of units in one pack (1 or more): only whole packs are ordered.

    .PARAMETER ExpectedConsumption
        Optional: the expected consumption until the next delivery, with the
        planned activities (0 or more). Only used together with AvgPerDay.

    .EXAMPLE
        Measure-PSBarOrderQuantity -AvgPerDay 4 -LeadTimeDays 2 -ReviewDays 7 -MinStock 24 -CurrentStock 30 -PackSize 24

        Target 4 x 9 + 24 = 60, needed 30, so 2 packs: OrderQuantity 48.

    .EXAMPLE
        Measure-PSBarOrderQuantity -AvgPerDay 4 -ExpectedConsumption 44 -LeadTimeDays 2 -ReviewDays 7 -MinStock 24 -CurrentStock 30 -PackSize 24

        A party in the period: target 44 + 24 = 68, needed 38, so 2 packs;
        Reason Activity only when that is more packs than without the party.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param (
        [AllowNull()]
        [Nullable[double]]$AvgPerDay,

        [Parameter(Mandatory = $true)]
        [ValidateRange(0, 3650)]
        [int]$LeadTimeDays,

        [Parameter(Mandatory = $true)]
        [ValidateRange(1, 3650)]
        [int]$ReviewDays,

        [Parameter(Mandatory = $true)]
        [ValidateRange(0, 2147483647)]
        [int]$MinStock,

        [Parameter(Mandatory = $true)]
        [ValidateRange(0, 2147483647)]
        [int]$CurrentStock,

        [Parameter(Mandatory = $true)]
        [ValidateRange(1, 100000)]
        [int]$PackSize,

        [AllowNull()]
        [Nullable[double]]$ExpectedConsumption
    )

    # A validation attribute would also refuse $null, so the range of the
    # nullable value is checked here.
    if (($null -ne $AvgPerDay) -and (($AvgPerDay -lt 0) -or [double]::IsNaN($AvgPerDay) -or [double]::IsInfinity($AvgPerDay))) {
        throw "AvgPerDay must be 0 or more, or empty when there is no consumption data; got '$AvgPerDay'."
    }

    if (($null -ne $ExpectedConsumption) -and (($ExpectedConsumption -lt 0) -or [double]::IsNaN($ExpectedConsumption) -or [double]::IsInfinity($ExpectedConsumption))) {
        throw "ExpectedConsumption must be 0 or more; got '$ExpectedConsumption'."
    }

    $raisedByActivity = $false
    if ($null -eq $AvgPerDay) {
        $target = $MinStock
        $reason = 'NoHistory'
    }
    else {
        $target = [int][math]::Ceiling(([double]$AvgPerDay * ($LeadTimeDays + $ReviewDays)) + $MinStock)
        $reason = 'Consumption'
        if ($CurrentStock -lt $MinStock) { $reason = 'BelowMinimum' }

        if ($null -ne $ExpectedConsumption) {
            # Whole packs without and with the activities: Activity only when
            # the activities really make the order bigger.
            $packsWithout = [math]::Max(0, [int][math]::Ceiling(($target - $CurrentStock) / $PackSize))
            $target = [int][math]::Ceiling([double]$ExpectedConsumption + $MinStock)
            $packsWith = [math]::Max(0, [int][math]::Ceiling(($target - $CurrentStock) / $PackSize))
            $raisedByActivity = ($packsWith -gt $packsWithout)
        }
    }

    $needed = $target - $CurrentStock
    $packs  = 0
    if ($needed -le 0) {
        $needed = 0
        if ($reason -ne 'NoHistory') { $reason = 'Sufficient' }
    }
    else {
        $packs = [int][math]::Ceiling($needed / $PackSize)
        if ($raisedByActivity -and ($reason -eq 'Consumption')) { $reason = 'Activity' }
    }

    [PSCustomObject]@{
        TargetStock   = $target
        Needed        = $needed
        Packs         = $packs
        OrderQuantity = $packs * $PackSize
        Reason        = $reason
    }
}
