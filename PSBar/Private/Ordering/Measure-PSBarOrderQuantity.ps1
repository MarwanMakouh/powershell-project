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

    .EXAMPLE
        Measure-PSBarOrderQuantity -AvgPerDay 4 -LeadTimeDays 2 -ReviewDays 7 -MinStock 24 -CurrentStock 30 -PackSize 24

        Target 4 x 9 + 24 = 60, needed 30, so 2 packs: OrderQuantity 48.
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
        [int]$PackSize
    )

    # A validation attribute would also refuse $null, so the range of the
    # nullable value is checked here.
    if (($null -ne $AvgPerDay) -and (($AvgPerDay -lt 0) -or [double]::IsNaN($AvgPerDay) -or [double]::IsInfinity($AvgPerDay))) {
        throw "AvgPerDay must be 0 or more, or empty when there is no consumption data; got '$AvgPerDay'."
    }

    if ($null -eq $AvgPerDay) {
        $target = $MinStock
        $reason = 'NoHistory'
    }
    else {
        $target = [int][math]::Ceiling(([double]$AvgPerDay * ($LeadTimeDays + $ReviewDays)) + $MinStock)
        $reason = 'Consumption'
        if ($CurrentStock -lt $MinStock) { $reason = 'BelowMinimum' }
    }

    $needed = $target - $CurrentStock
    $packs  = 0
    if ($needed -le 0) {
        $needed = 0
        if ($reason -ne 'NoHistory') { $reason = 'Sufficient' }
    }
    else {
        $packs = [int][math]::Ceiling($needed / $PackSize)
    }

    [PSCustomObject]@{
        TargetStock   = $target
        Needed        = $needed
        Packs         = $packs
        OrderQuantity = $packs * $PackSize
        Reason        = $reason
    }
}
