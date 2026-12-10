function Measure-PSBarExpectedConsumption {
    <#
    .SYNOPSIS
        Adds up the expected consumption over a period: per day the average
        consumption times the factor of that day.

    .DESCRIPTION
        A pure calculation:

          expected = sum over the days of AvgPerDay x factor of the day

        4 per day over 9 days is 36; with one party with factor 3 among them
        it is 8 x 4 + 1 x 12 = 44. The result is rounded to 2 decimals.

    .PARAMETER AvgPerDay
        The average consumption per day, 0 or more.

    .PARAMETER DayFactor
        The factor of every day of the period (1 on a day without activity).

    .EXAMPLE
        Measure-PSBarExpectedConsumption -AvgPerDay 4 -DayFactor 1, 1, 1, 1, 3, 1, 1, 1, 1

        Returns 44.

    .EXAMPLE
        Measure-PSBarExpectedConsumption -AvgPerDay 4 -DayFactor (1..9 | ForEach-Object { 1 })

        Returns 36: without activities, the average times the number of days.
    #>
    [CmdletBinding()]
    [OutputType([double])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateScript({ if ($_ -lt 0) { throw 'AvgPerDay must be 0 or more.' }; $true })]
        [double]$AvgPerDay,

        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [double[]]$DayFactor
    )

    $total = 0.0
    foreach ($factor in $DayFactor) {
        $total += $AvgPerDay * $factor
    }
    [math]::Round($total, 2)
}
