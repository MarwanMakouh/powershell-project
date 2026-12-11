#Requires -Version 5.1
<#
.SYNOPSIS
    Fills the bar locations of the lab with four weeks of demo history:
    daily stock counts and weekly deliveries. ONLY for the lab and the demo.

.DESCRIPTION
    ONLY FOR THE LAB AND THE DEMO: this script writes invented stock counts
    and deliveries into the databases of the bar locations, as if they had
    been entered over the last weeks. Never run it in a real environment.

    Runs on PSBAR-CENTRAL, as an account with the Admin role (for example
    BAR\Administrator, member of PSBar-Admins). For every bar location in
    -ComputerName it simulates -Days days (default 28, four weeks), ending
    yesterday, and writes the result with Invoke-Command on that location:

      - one stock count per day at 22:00 UTC, with every active product,
        through New-PSBarStockCount -CountedUtc
      - one delivery per supplier per week at 08:00 UTC, on a fixed weekday
        per supplier, through Add-PSBarDelivery -DeliveredUtc. A product is
        delivered in whole packs when its stock is under what is needed until
        the next delivery

    The consumption is made to look real: beer and soft drinks sell more
    than water and snacks, wine the least; Saturday and Sunday sell 60% more
    than a weekday; every product and every day gets some randomness. The
    second location sells less than the first. With the same -Seed the
    history is the same every time.

    One deliberate anomaly: on the first location, one delivery of the first
    beer (about a week before the end) arrives, but is NOT registered. The
    next count then shows more stock than possible, so Get-PSBarConsumption
    reports that interval as an anomaly (negative consumption). That makes
    the detection visible in the demo.

    Activities (version 1.1.0): two parties and a family day in the last
    week, 6, 4 and 2 days before yesterday, from 08:00 to 22:00 UTC, for all
    locations. The script creates the activity types Feest and Familiedag
    when they are missing, and the activities on the central host when they
    do not exist yet. With -Continue an activity is only planned on a day
    that every location simulates in this run: on an older day the history
    exists already, without the higher consumption, and the factor learned
    from it would be wrong. So a run that adds only a few days may plan
    fewer activities, or none. On those days the consumption is clearly higher, most
    of all for beer and soft drinks (Feest: beer x3, soft drinks x2.5;
    Familiedag: soft drinks x3, beer x1.8), and every location gets an extra,
    registered delivery that morning, so the stock does not run out and the
    higher consumption can really be measured. After Sync-PSBarData,
    Update-PSBarActivityFactor learns the factors from them.

    A location that already has stock counts is skipped with a warning,
    unless -Force or -Continue is given. With -Force the history is added to
    what is there; for a clean demo, start from bar locations without
    counts. With -Continue the history goes on from the newest count of the
    location, with its stock, up to yesterday: no day is written twice. A
    location whose newest count is from yesterday or today has nothing to
    add. The deliberate anomaly is only made in a new history, not with
    -Continue.

    Afterwards, Sync-PSBarData brings the history to the central host.

    Returns one object per location with HostName, Location, Status
    (Created, Skipped or Failed), Counts, Deliveries, FromUtc, ToUtc,
    AnomalyProduct, AnomalyUtc, ActivityDays and Message.

.PARAMETER ComputerName
    The bar locations. Default: every bar location of the central host
    (Endpoints, or the AD group of EndpointGroup), so every HostName in the
    configuration of the central host.

.PARAMETER Days
    Number of days of history (7-90). Default: 28.

.PARAMETER Seed
    Start value of the random numbers. The same seed gives the same history.

.PARAMETER Credential
    Account for Invoke-Command. Without it, the current account is used.
    Needed when this script runs in a PowerShell Direct session from the
    Hyper-V host (the Kerberos "second hop", see Test-PSBarLab.ps1).

.PARAMETER Force
    Also fill a location that already has stock counts.

.PARAMETER Continue
    For a location that already has stock counts: go on from its newest
    count up to yesterday, with the stock of that count.

.EXAMPLE
    .\New-PSBarDemoHistory.ps1
    Sync-PSBarData

    Fills every bar location without counts with four weeks of history, then
    brings it to the central host.

.EXAMPLE
    .\New-PSBarDemoHistory.ps1 -ComputerName PSBAR-CAFE -Days 14 -Force -WhatIf

    Shows what would be written to the cafetaria, without writing it.

.EXAMPLE
    .\New-PSBarDemoHistory.ps1 -Continue
    Sync-PSBarData
    Update-PSBarActivityFactor

    Adds the days since the newest count of every location, with the demo
    activities, and learns the activity factors from them.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [ValidateNotNullOrEmpty()]
    [string[]]$ComputerName,

    [ValidateRange(7, 90)]
    [int]$Days = 28,

    [int]$Seed = 2026,

    [ValidateNotNull()]
    [pscredential]$Credential,

    [switch]$Force,

    [switch]$Continue
)

$ErrorActionPreference = 'Stop'
Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\PSBar\PSBar.psd1') -Force

$config = Get-PSBarConfig -Force
if ($config.HostRole -ne 'Central') {
    throw "Run this script on the central host; this computer has HostRole '$($config.HostRole)'."
}
# The bar locations, from the configuration or the AD group (EndpointSource).
$endpoints = @(& (Get-Module -Name PSBar) { Get-PSBarEndpointList -Config $args[0] } $config)
if (-not $PSBoundParameters.ContainsKey('ComputerName')) {
    $ComputerName = @($endpoints | ForEach-Object { [string]$_.HostName })
}
$remoteParameters = @{}
if ($PSBoundParameters.ContainsKey('Credential')) { $remoteParameters['Credential'] = $Credential }

# --- The catalog, from the central host (the bar locations have the same) -------------------
$products  = @(Get-PSBarProduct | Where-Object { $_.Active } | Sort-Object -Property Name)
$suppliers = @(Get-PSBarSupplier | Sort-Object -Property Name)
if ($products.Count -eq 0) {
    throw 'The central catalog has no active products. Load the demo catalog with Initialize-PSBarCentral first.'
}

# Units per day on a weekday at the first location, per category.
$baseByCategory = @{ Bier = 12.0; Frisdrank = 10.0; Water = 7.0; Chips = 4.0; Chocolade = 3.0; Wijn = 1.0 }
$weekendFactor  = 1.6
$iso            = 'yyyy-MM-ddTHH:mm:ssZ'
$culture        = [Globalization.CultureInfo]::InvariantCulture

# Every supplier delivers on its own weekday: Monday, Wednesday, Friday, ...
$deliveryDay  = @{}
$leadTimeDays = @{}
for ($i = 0; $i -lt $suppliers.Count; $i++) {
    $deliveryDay[[string]$suppliers[$i].Name]  = [DayOfWeek](((2 * $i) + 1) % 7)
    $leadTimeDays[[string]$suppliers[$i].Name] = [int]$suppliers[$i].LeadTimeDays
}

$lastDay  = [DateTime]::SpecifyKind([DateTime]::UtcNow.Date.AddDays(-1), [DateTimeKind]::Utc)
$firstDay = $lastDay.AddDays(-($Days - 1))

# The deliberate anomaly: the first beer (or else the first product), on the
# last delivery day of its supplier at least 3 days before the end.
$anomalyProduct = $products | Where-Object { $_.Category -eq 'Bier' } | Select-Object -First 1
if ($null -eq $anomalyProduct) { $anomalyProduct = $products[0] }
$anomalyDate = $null
for ($day = $lastDay.AddDays(-3); $day -gt $firstDay; $day = $day.AddDays(-1)) {
    if ($day.DayOfWeek -eq $deliveryDay[[string]$anomalyProduct.Supplier]) { $anomalyDate = $day; break }
}

# --- The demo activities: two parties and a family day in the last week ----------------------
# Extra consumption per category on such a day. Beer and soft drinks rise most.
$activityBoost = @{
    Feest      = @{ Bier = 3.0; Frisdrank = 2.5; Water = 1.5; Chips = 2.0; Chocolade = 1.5; Wijn = 1.5 }
    Familiedag = @{ Bier = 1.8; Frisdrank = 3.0; Water = 1.8; Chips = 2.0; Chocolade = 2.0; Wijn = 1.2 }
}
# --- The newest count of every location, before the activities are planned ---------------
# With -Continue a location only simulates the days after its newest count. An
# activity on an earlier day would fall in history that was written without it:
# that day has a normal consumption, and the factor learned from it is about 1.
# So the demo activities are only planned on days that every location simulates.
$newestByHost = @{}
foreach ($hostName in $ComputerName) {
    try {
        $newestByHost[$hostName] = @(Invoke-Command -ComputerName $hostName @remoteParameters -ScriptBlock {
                Import-Module -Name PSBar -ErrorAction Stop
                Get-PSBarStockCount -Last 1 -IncludeLines -ErrorAction Stop
            })
    }
    catch {
        # Reported for this location further on.
        $newestByHost[$hostName] = $_
    }
}
$plannedFrom = $firstDay
if ($Continue) {
    foreach ($hostName in $ComputerName) {
        $newest = $newestByHost[$hostName]
        if (($newest -is [System.Management.Automation.ErrorRecord]) -or (@($newest).Count -eq 0)) { continue }
        $newestUtc = [DateTime]::Parse([string]@($newest)[0].CountedUtc, $culture, [Globalization.DateTimeStyles]'AdjustToUniversal, AssumeUniversal')
        $simulatedFrom = [DateTime]::SpecifyKind($newestUtc.Date.AddDays(1), [DateTimeKind]::Utc)
        if ($simulatedFrom -gt $plannedFrom) { $plannedFrom = $simulatedFrom }
    }
}

$activityPlan = @(@(
        @{ Name = 'Verjaardagsfeest (demo)'; Type = 'Feest';      Day = $lastDay.AddDays(-6) }
        @{ Name = 'Familiedag (demo)';       Type = 'Familiedag'; Day = $lastDay.AddDays(-4) }
        @{ Name = 'Kerstfeest (demo)';       Type = 'Feest';      Day = $lastDay.AddDays(-2) }
    ) | Where-Object {
        if ($_.Day -ge $plannedFrom) { return $true }
        Write-Verbose "Demo activity '$($_.Name)' on $($_.Day.ToString('yyyy-MM-dd', $culture)) is not planned: not every location simulates that day."
        $false
    })
$activityOn = @{}
foreach ($item in $activityPlan) { $activityOn[$item.Day.ToString('yyyy-MM-dd', $culture)] = $item.Type }
# The anomaly must not fall on an activity day: one more week back when it does.
while (($null -ne $anomalyDate) -and $activityOn.ContainsKey($anomalyDate.ToString('yyyy-MM-dd', $culture))) {
    $anomalyDate = $anomalyDate.AddDays(-7)
    if ($anomalyDate -le $firstDay) { $anomalyDate = $null }
}

if ($PSCmdlet.ShouldProcess('the central host', 'Create the demo activity types and activities when they are missing')) {
    foreach ($typeName in 'Feest', 'Familiedag') {
        if ($null -eq (Get-PSBarActivityType -Name $typeName)) {
            $null = New-PSBarActivityType -Name $typeName -DefaultFactor 1.5 -Confirm:$false
        }
    }
    foreach ($item in $activityPlan) {
        $start = $item.Day.AddHours(8)
        $end   = $item.Day.AddHours(22)
        $exists = @(Get-PSBarActivity -From $start -To $end | Where-Object { $_.Name -eq $item.Name }).Count -gt 0
        if (-not $exists) {
            $null = New-PSBarActivity -Name $item.Name -Type $item.Type -Start $start -End $end -Confirm:$false
        }
    }
}

$position = 0
foreach ($hostName in $ComputerName) {
    $position++
    $locationName = [string](@($endpoints | Where-Object { $_.HostName -eq $hostName }) | Select-Object -First 1).LocationName
    $result = [ordered]@{
        HostName = $hostName; Location = $locationName; Status = 'Skipped'; Counts = 0; Deliveries = 0
        FromUtc = $firstDay.AddHours(22).ToString($iso, $culture); ToUtc = $lastDay.AddHours(22).ToString($iso, $culture)
        AnomalyProduct = $null; AnomalyUtc = $null; ActivityDays = @(); Message = ''
    }

    try {
        # --- Only a location without counts, unless -Force or -Continue ---
        # Read once, before the activities were planned.
        $newest = $newestByHost[$hostName]
        if ($newest -is [System.Management.Automation.ErrorRecord]) { throw $newest }
        $newest = @($newest)
        $existing = $newest.Count
        $startStock = @{}
        $locationFirstDay = $firstDay
        $continuing = $false
        if (($existing -gt 0) -and $Continue) {
            # Go on from the day after the newest count, with its stock.
            $newestUtc = [DateTime]::Parse([string]$newest[0].CountedUtc, $culture, [Globalization.DateTimeStyles]'AdjustToUniversal, AssumeUniversal')
            $locationFirstDay = [DateTime]::SpecifyKind($newestUtc.Date.AddDays(1), [DateTimeKind]::Utc)
            if ($locationFirstDay -gt $lastDay) {
                $result.Message = "$hostName is up to date: its newest count is from $($newestUtc.ToString('yyyy-MM-dd', $culture))."
                Write-Verbose $result.Message
                [PSCustomObject]$result
                continue
            }
            foreach ($line in @($newest[0].Lines)) { $startStock[[string]$line.ProductId] = [int]$line.Quantity }
            $continuing = $true
            $result.FromUtc = $locationFirstDay.AddHours(22).ToString($iso, $culture)
        }
        elseif (($existing -gt 0) -and -not $Force) {
            $result.Message = "$hostName already has stock counts. Use -Continue to go on from the newest count, or -Force to add the demo history anyway."
            Write-Warning $result.Message
            [PSCustomObject]$result
            continue
        }

        # --- Simulate: per day the delivery (08:00), the sales, the count (22:00) ---
        $random        = New-Object -TypeName System.Random -ArgumentList ($Seed + $position)
        $locationScale = 1.0
        if ($position -gt 1) { $locationScale = 0.6 }
        $withAnomaly   = ($position -eq 1) -and ($null -ne $anomalyDate) -and -not $continuing

        $model = @{}
        foreach ($product in $products) {
            $base = 2.0
            if ($baseByCategory.ContainsKey([string]$product.Category)) { $base = $baseByCategory[[string]$product.Category] }
            $perDay = $base * $locationScale * (0.5 + $random.NextDouble())
            $stock = [int][math]::Ceiling(([int]$product.MinStock) + (7 * $perDay))
            if ($startStock.ContainsKey([string]$product.Id)) { $stock = $startStock[[string]$product.Id] }
            $model[[string]$product.Id] = @{
                PerDay = $perDay
                Stock  = $stock
            }
        }

        $counts     = New-Object -TypeName 'System.Collections.Generic.List[object]'
        $deliveries = New-Object -TypeName 'System.Collections.Generic.List[object]'
        for ($day = $locationFirstDay; $day -le $lastDay; $day = $day.AddDays(1)) {
            $isWeekend = ($day.DayOfWeek -eq [DayOfWeek]::Saturday) -or ($day.DayOfWeek -eq [DayOfWeek]::Sunday)
            $activityType = $activityOn[$day.ToString('yyyy-MM-dd', $culture)]
            if ($activityType) { $result.ActivityDays += $day.ToString('yyyy-MM-dd', $culture) }
            $lines = New-Object -TypeName 'System.Collections.Generic.List[object]'
            foreach ($product in $products) {
                $state    = $model[[string]$product.Id]
                $supplier = [string]$product.Supplier
                $packSize = [int]$product.PackSize

                # Weekly delivery, not on the first day of a new history (that
                # count is the starting point). With -Continue the newest count
                # is the starting point, so the first day may have a delivery.
                if ((($day -gt $locationFirstDay) -or $continuing) -and $deliveryDay.ContainsKey($supplier) -and ($day.DayOfWeek -eq $deliveryDay[$supplier])) {
                    $target   = [int][math]::Ceiling(([int]$product.MinStock) + ($state.PerDay * (7 + $leadTimeDays[$supplier])))
                    $quantity = 0
                    if ($state.Stock -lt $target) { $quantity = [int][math]::Ceiling(($target - $state.Stock) / $packSize) * $packSize }
                    $isAnomaly = $withAnomaly -and ($product.Id -eq $anomalyProduct.Id) -and ($day -eq $anomalyDate)
                    if ($isAnomaly) {
                        # Large enough to stay above one day of sales: the next count must show too much.
                        $quantity = [math]::Max($quantity, 3 * $packSize)
                    }
                    if ($quantity -gt 0) {
                        $state.Stock += $quantity
                        $deliveredUtc = $day.AddHours(8).ToString($iso, $culture)
                        if ($isAnomaly) {
                            # Arrives, but is not registered.
                            $result.AnomalyProduct = [string]$product.Name
                            $result.AnomalyUtc     = $deliveredUtc
                        }
                        else {
                            $deliveries.Add([PSCustomObject]@{ ProductId = [string]$product.Id; Quantity = $quantity; DeliveredUtc = $deliveredUtc })
                        }
                    }
                }

                # An activity: more sales, and an extra delivery that morning, so
                # the stock lasts and the higher consumption can be measured.
                $boost = 1.0
                if ($activityType -and $activityBoost[$activityType].ContainsKey([string]$product.Category)) {
                    $boost = $activityBoost[$activityType][[string]$product.Category]
                    $neededToday = [int][math]::Ceiling($state.PerDay * $boost * 2)
                    if ($state.Stock -lt $neededToday) {
                        $extra = [int][math]::Ceiling(($neededToday - $state.Stock) / $packSize) * $packSize
                        $state.Stock += $extra
                        $deliveries.Add([PSCustomObject]@{ ProductId = [string]$product.Id; Quantity = $extra; DeliveredUtc = $day.AddHours(7).ToString($iso, $culture) })
                    }
                }

                # Sales of the day, with randomness, never more than the stock.
                $factor = 0.7 + (0.6 * $random.NextDouble())
                if ($isWeekend) { $factor *= $weekendFactor }
                $factor *= $boost
                $sold = [math]::Min($state.Stock, [int][math]::Round($state.PerDay * $factor))
                $state.Stock -= $sold
                $lines.Add([PSCustomObject]@{ ProductId = [string]$product.Id; Quantity = $state.Stock })
            }
            $counts.Add([PSCustomObject]@{ CountedUtc = $day.AddHours(22).ToString($iso, $culture); Lines = $lines.ToArray() })
        }

        $target = "$hostName ($locationName): $($counts.Count) stock count(s) and $($deliveries.Count) delivery(ies) from $($result.FromUtc) to $($result.ToUtc)"
        if (-not $PSCmdlet.ShouldProcess($target, 'Write demo history')) { continue }

        # --- Write on the location. Lists in lists are serialized with depth 5,
        # because remoting would turn the deeper levels into text. ---
        $plan = [System.Management.Automation.PSSerializer]::Serialize(@{ Counts = $counts.ToArray(); Deliveries = $deliveries.ToArray() }, 5)
        $written = Invoke-Command -ComputerName $hostName @remoteParameters -ArgumentList $plan -ScriptBlock {
            param ($planXml)
            $ErrorActionPreference = 'Stop'
            Import-Module -Name PSBar
            $plan    = [System.Management.Automation.PSSerializer]::Deserialize($planXml)
            $culture = [Globalization.CultureInfo]::InvariantCulture
            $styles  = [Globalization.DateTimeStyles]'AdjustToUniversal, AssumeUniversal'

            $deliveryRows = @(foreach ($delivery in @($plan.Deliveries)) {
                    [PSCustomObject]@{
                        ProductId    = [string]$delivery.ProductId
                        Quantity     = [int]$delivery.Quantity
                        DeliveredUtc = [DateTime]::Parse([string]$delivery.DeliveredUtc, $culture, $styles)
                    }
                })
            $savedDeliveries = 0
            if ($deliveryRows.Count -gt 0) { $savedDeliveries = @($deliveryRows | Add-PSBarDelivery -Confirm:$false).Count }

            $savedCounts = 0
            foreach ($count in @($plan.Counts)) {
                $lines = @(foreach ($line in @($count.Lines)) { [PSCustomObject]@{ ProductId = [string]$line.ProductId; Quantity = [int]$line.Quantity } })
                $countedUtc = [DateTime]::Parse([string]$count.CountedUtc, $culture, $styles)
                $null = $lines | New-PSBarStockCount -CountedUtc $countedUtc -Confirm:$false
                $savedCounts++
            }
            New-Object -TypeName PSObject -Property @{ Counts = $savedCounts; Deliveries = $savedDeliveries }
        }

        $result.Status     = 'Created'
        $result.Counts     = [int]$written.Counts
        $result.Deliveries = [int]$written.Deliveries
        $result.Message    = "Demo history written. Run Sync-PSBarData to bring it to the central host."
        if ($null -ne $result.AnomalyProduct) {
            $result.Message += " Deliberate anomaly: the delivery of $($result.AnomalyProduct) on $($result.AnomalyUtc) was not registered."
        }
    }
    catch {
        $result.Status  = 'Failed'
        $result.Message = $_.Exception.Message
        Write-Warning "${hostName}: $($_.Exception.Message)"
    }
    [PSCustomObject]$result
}
