function Measure-PSBarActivityFactor {
    <#
    .SYNOPSIS
        Measures how much an activity changes the consumption of one product
        category.

    .DESCRIPTION
        A pure calculation: no database, no configuration, no log. The same
        input always gives the same output.

        It gets, for one category, the consumption per day of every interval
        between two counts (from Measure-PSBarConsumptionInterval, added up
        over the products of the category):

          ActivityPerDay  the intervals with the activity
          NormalPerDay    the intervals without any activity

        and returns the measured factor:

          factor = average of ActivityPerDay / average of NormalPerDay

        So 4 per day normally and 12 per day during the party gives 3.

        No measurement ($null) when:
          - there are fewer than -MinimumNormalIntervals normal intervals
            (default 3): the normal consumption is not known well enough
          - there is no interval with the activity
          - the normal consumption is 0: there is nothing to compare with

    .PARAMETER ActivityPerDay
        Consumption per day in the intervals with the activity. May be empty.

    .PARAMETER NormalPerDay
        Consumption per day in the intervals without any activity. May be
        empty.

    .PARAMETER MinimumNormalIntervals
        The fewest normal intervals for a measurement, 1 to 100. Default: 3.

    .EXAMPLE
        Measure-PSBarActivityFactor -ActivityPerDay 12 -NormalPerDay 4, 4, 4

        Returns Factor 3.

    .EXAMPLE
        Measure-PSBarActivityFactor -ActivityPerDay 12 -NormalPerDay 4, 4

        Returns nothing: two normal intervals are too few.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [double[]]$ActivityPerDay,

        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [double[]]$NormalPerDay,

        [ValidateRange(1, 100)]
        [int]$MinimumNormalIntervals = 3
    )

    if (@($NormalPerDay).Count -lt $MinimumNormalIntervals) {
        Write-Verbose "No measurement: $(@($NormalPerDay).Count) normal interval(s), at least $MinimumNormalIntervals needed."
        return
    }
    if (@($ActivityPerDay).Count -eq 0) {
        Write-Verbose 'No measurement: no interval with the activity.'
        return
    }

    $normal   = ($NormalPerDay | Measure-Object -Average).Average
    $activity = ($ActivityPerDay | Measure-Object -Average).Average
    if ($normal -le 0) {
        Write-Verbose 'No measurement: the normal consumption is 0.'
        return
    }

    [PSCustomObject]@{
        Factor            = [math]::Round($activity / $normal, 4)
        ActivityPerDay    = [math]::Round($activity, 4)
        NormalPerDay      = [math]::Round($normal, 4)
        ActivityIntervals = @($ActivityPerDay).Count
        NormalIntervals   = @($NormalPerDay).Count
    }
}
