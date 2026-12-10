function Get-PSBarForecast {
    <#
    .SYNOPSIS
        Forecasts the consumption per product and location, day by day, with
        the planned activities.

    .DESCRIPTION
        For every product and location with a consumption history
        (Get-PSBarConsumption over the last -ConsumptionDays days), and for
        every day of the period from now:

          expected consumption of the day = AvgPerDay x factor of the day

        The factor of a day comes from the activities that overlap it and
        apply to the location (its own activities and those for all
        locations). Several activities on one day: the highest factor. The
        factor of an activity is the one learned for its type and the
        category of the product (Update-PSBarActivityFactor), or the
        DefaultFactor of its type when nothing was learned yet. A day without
        activity has factor 1.

        The period is -Days days of 24 hours from now. Without -Days it is the
        order period of the product: LeadTimeDays + ReviewDays of its
        supplier, the time its stock must last (see Get-PSBarOrderProposal).
        A product without supplier is then skipped.

        By default one PSBar.Forecast object per product and location with
        Location, Product, Category, AvgPerDay, Days, ExpectedConsumption
        (the sum over the days), WithoutActivities (AvgPerDay x Days),
        PlannedActivities (the names of the activities in the period),
        LocationId and ProductId. ExpectedConsumption is empty when AvgPerDay
        is empty (only anomalies).

        With -Detailed one PSBar.ForecastDay object per day instead: Location,
        Product, Day, Date (the local date the day starts on), AvgPerDay,
        Factor, Expected and Activities.

    .PARAMETER Location
        Names of the locations, wildcards allowed. Omitted: every location.

    .PARAMETER Product
        Names of the products, wildcards allowed. Omitted: every product.

    .PARAMETER Days
        The period in days (1-3650). Default: the order period of every
        product (LeadTimeDays + ReviewDays of its supplier).

    .PARAMETER ConsumptionDays
        The window of the average consumption, in days back (1-3650).
        Default: 28, the same as Get-PSBarOrderProposal.

    .PARAMETER Detailed
        Return one object per day instead of one per product.

    .EXAMPLE
        Get-PSBarForecast -Location 'Cafetaria' | Where-Object PlannedActivities | Format-Table Product, AvgPerDay, Days, WithoutActivities, ExpectedConsumption

        Shows the products of the cafetaria whose forecast an activity changes.

    .EXAMPLE
        Get-PSBarForecast -Location 'Cafetaria' -Product 'Leffe*' -Days 14 -Detailed | Format-Table Date, Factor, Expected, Activities

        Shows the forecast of the Leffe products for the next two weeks, day
        by day.

    .NOTES
        Role:     Manager.
        Runs on:  The central host.
        Changes:  Nothing, it only reads.

        Get-PSBarOrderProposal uses this forecast.

    .LINK
        about_PSBar
    #>
    [CmdletBinding()]
    [OutputType('PSBar.Forecast', 'PSBar.ForecastDay')]
    param (
        [ValidateNotNullOrEmpty()]
        [SupportsWildcards()]
        [string[]]$Location,

        [ValidateNotNullOrEmpty()]
        [SupportsWildcards()]
        [string[]]$Product,

        [ValidateRange(1, 3650)]
        [int]$Days,

        [ValidateRange(1, 3650)]
        [int]$ConsumptionDays = 28,

        [switch]$Detailed
    )

    Assert-PSBarHostRole -HostRole Central -Reason 'The forecast is made from the synchronized data on the central host.'
    Assert-PSBarPermission -Role Manager

    $culture   = [Globalization.CultureInfo]::InvariantCulture
    $utcStyles = [Globalization.DateTimeStyles]'AdjustToUniversal, AssumeUniversal'
    $now       = [DateTime]::UtcNow
    $nowText   = $now.ToString('yyyy-MM-ddTHH:mm:ssZ', $culture)

    # --- The average consumption -----------------------------------------------------------
    $consumptionParameters = @{ Days = $ConsumptionDays; ErrorAction = 'Stop'; WarningAction = 'SilentlyContinue' }
    if ($PSBoundParameters.ContainsKey('Location')) { $consumptionParameters['Location'] = $Location }
    if ($PSBoundParameters.ContainsKey('Product')) { $consumptionParameters['Product'] = $Product }
    $consumption = @(Get-PSBarConsumption @consumptionParameters)
    if ($consumption.Count -eq 0) {
        Write-Verbose 'No consumption history, so no forecast.'
        return
    }

    # --- Products, activities and learned factors --------------------------------------------
    $productInfo = @{}
    foreach ($row in @(Invoke-PSBarQuery -ErrorAction Stop -Query @'
SELECT p.Id, p.Category, s.LeadTimeDays, s.ReviewDays
  FROM Product p
  LEFT JOIN Supplier s ON s.Id = p.SupplierId;
'@)) {
        $productInfo[[string]$row.Id] = $row
    }

    $activities = @()
    $learned    = @{}
    try {
        $activities = @(Invoke-PSBarQuery -ErrorAction Stop -SqlParameters @{ Now = $nowText } -Query @'
SELECT a.Name, a.ActivityTypeId, a.LocationId, a.StartUtc, a.EndUtc, t.DefaultFactor
  FROM Activity a
  JOIN ActivityType t ON t.Id = a.ActivityTypeId
 WHERE a.EndUtc > @Now
 ORDER BY a.StartUtc;
'@ | ForEach-Object {
                [PSCustomObject]@{
                    Name           = [string]$_.Name
                    ActivityTypeId = [string]$_.ActivityTypeId
                    LocationId     = $_.LocationId
                    StartUtc       = [DateTime]::Parse([string]$_.StartUtc, $culture, $utcStyles)
                    EndUtc         = [DateTime]::Parse([string]$_.EndUtc, $culture, $utcStyles)
                    DefaultFactor  = [double]$_.DefaultFactor
                }
            })
        foreach ($row in @(Invoke-PSBarQuery -ErrorAction Stop -Query 'SELECT ActivityTypeId, Category, Factor FROM ActivityFactor;')) {
            $learned["$($row.ActivityTypeId)|$($row.Category)"] = [double]$row.Factor
        }
    }
    catch {
        # A central database without the activity tables (schema older than
        # 5): forecast without activities, so the order proposal still works.
        Write-Warning "No activities used in the forecast: $($_.Exception.Message) Run Initialize-PSBarDatabase to bring the schema up to date."
        $activities = @()
        $learned    = @{}
    }

    # --- One forecast per product and location ----------------------------------------------
    foreach ($row in $consumption) {
        $info = $productInfo[[string]$row.ProductId]
        if ($null -eq $info) { continue }
        $period = $Days
        if (-not $PSBoundParameters.ContainsKey('Days')) {
            if (($null -eq $info.LeadTimeDays) -or ($info.LeadTimeDays -is [DBNull])) {
                Write-Verbose "Product '$($row.Product)' has no supplier, so no order period: skipped."
                continue
            }
            $period = [int]$info.LeadTimeDays + [int]$info.ReviewDays
        }
        $category  = [string]$info.Category
        $dayFactor = @(Get-PSBarActivityDayFactor -Activity $activities -LearnedFactor $learned -LocationId ([string]$row.LocationId) `
                -Category $category -StartUtc $now -Days $period)
        $average = $row.AvgPerDay

        if ($Detailed) {
            foreach ($day in $dayFactor) {
                $expected = $null
                if ($null -ne $average) { $expected = [math]::Round([double]$average * $day.Factor, 2) }
                [PSCustomObject]@{
                    PSTypeName = 'PSBar.ForecastDay'
                    Location   = [string]$row.Location
                    Product    = [string]$row.Product
                    Day        = $day.Day
                    Date       = $day.FromUtc.ToLocalTime().ToString('yyyy-MM-dd', $culture)
                    AvgPerDay  = $average
                    Factor     = $day.Factor
                    Expected   = $expected
                    Activities = $day.Activities
                    LocationId = [string]$row.LocationId
                    ProductId  = [string]$row.ProductId
                }
            }
            continue
        }

        $expectedTotal = $null
        $without       = $null
        if ($null -ne $average) {
            $expectedTotal = Measure-PSBarExpectedConsumption -AvgPerDay ([double]$average) -DayFactor @($dayFactor | ForEach-Object { $_.Factor })
            $without       = [math]::Round([double]$average * $period, 2)
        }
        [PSCustomObject]@{
            PSTypeName          = 'PSBar.Forecast'
            Location            = [string]$row.Location
            Product             = [string]$row.Product
            Category            = $category
            AvgPerDay           = $average
            Days                = $period
            ExpectedConsumption = $expectedTotal
            WithoutActivities   = $without
            PlannedActivities   = @($dayFactor | ForEach-Object { $_.Activities } | Where-Object { $_ } | Select-Object -Unique)
            LocationId          = [string]$row.LocationId
            ProductId           = [string]$row.ProductId
        }
    }
}
