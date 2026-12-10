function Get-PSBarActivityDayFactor {
    <#
    .SYNOPSIS
        Returns, for every day of a period, the factor of the activities on
        that day for one location and product category.

    .DESCRIPTION
        A pure calculation: no database, no configuration. The period starts
        at -StartUtc and has -Days days of 24 hours: day 1 runs from
        StartUtc up to (not including) StartUtc + 1 day, and so on.

        An activity counts on a day when it overlaps that day, and when it
        applies to the location: its LocationId is -LocationId, or empty (all
        locations). Its factor is the learned factor of its type and the
        category (-LearnedFactor, key "<ActivityTypeId>|<Category>"), or the
        DefaultFactor of its type when nothing was learned yet.

        Several activities on one day: the highest factor counts, because the
        consumption does not multiply when two activities overlap. A day
        without activity has factor 1.

        Returns one object per day with Day (1, 2, ...), FromUtc, ToUtc,
        Factor and Activities (the names of the activities on that day).

    .PARAMETER Activity
        The activities: objects with Name, ActivityTypeId, LocationId (empty
        for all locations), StartUtc and EndUtc (DateTime in UTC) and
        DefaultFactor. May be empty.

    .PARAMETER LearnedFactor
        The learned factors: "<ActivityTypeId>|<Category>" to factor. May be
        empty.

    .PARAMETER LocationId
        The location of the forecast.

    .PARAMETER Category
        The product category of the forecast.

    .PARAMETER StartUtc
        Start of the period, in UTC.

    .PARAMETER Days
        Number of days, 1 to 3650.

    .EXAMPLE
        Get-PSBarActivityDayFactor -Activity $party -LearnedFactor @{} -LocationId $cafe -Category 'Bier' -StartUtc $now -Days 9

        Returns nine days; the day of the party has its factor, the others 1.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [AllowNull()]
        [object[]]$Activity,

        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [hashtable]$LearnedFactor,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$LocationId,

        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Category,

        [Parameter(Mandatory = $true)]
        [datetime]$StartUtc,

        [Parameter(Mandatory = $true)]
        [ValidateRange(1, 3650)]
        [int]$Days
    )

    $here = @($Activity | Where-Object {
            ($null -ne $_) -and (
                ($null -eq $_.LocationId) -or ($_.LocationId -is [DBNull]) -or ([string]$_.LocationId -eq '') -or
                ([string]$_.LocationId -eq $LocationId))
        })

    for ($day = 1; $day -le $Days; $day++) {
        $from = $StartUtc.AddDays($day - 1)
        $to   = $StartUtc.AddDays($day)
        $factor = 1.0
        $names  = New-Object -TypeName 'System.Collections.Generic.List[string]'
        foreach ($item in $here) {
            if (($item.StartUtc -ge $to) -or ($item.EndUtc -le $from)) { continue }
            $key = "$($item.ActivityTypeId)|$Category"
            $itemFactor = [double]$item.DefaultFactor
            if ($LearnedFactor.ContainsKey($key)) { $itemFactor = [double]$LearnedFactor[$key] }
            if ($names.Count -eq 0) { $factor = $itemFactor }
            elseif ($itemFactor -gt $factor) { $factor = $itemFactor }
            $names.Add([string]$item.Name)
        }
        [PSCustomObject]@{
            Day        = $day
            FromUtc    = $from
            ToUtc      = $to
            Factor     = $factor
            Activities = $names.ToArray()
        }
    }
}
