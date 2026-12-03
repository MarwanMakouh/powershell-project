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

    A location that already has stock counts is skipped with a warning,
    unless -Force is given. With -Force the history is added to what is
    there; for a clean demo, start from bar locations without counts.

    Afterwards, Sync-PSBarData brings the history to the central host.

    Returns one object per location with HostName, Location, Status
    (Created, Skipped or Failed), Counts, Deliveries, FromUtc, ToUtc,
    AnomalyProduct, AnomalyUtc and Message.

.PARAMETER ComputerName
    The bar locations. Default: every HostName in Endpoints in the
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

.EXAMPLE
    .\New-PSBarDemoHistory.ps1
    Sync-PSBarData

    Fills every bar location without counts with four weeks of history, then
    brings it to the central host.

.EXAMPLE
    .\New-PSBarDemoHistory.ps1 -ComputerName PSBAR-CAFE -Days 14 -Force -WhatIf

    Shows what would be written to the cafetaria, without writing it.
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

    [switch]$Force
)

$ErrorActionPreference = 'Stop'
Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\PSBar\PSBar.psd1') -Force

$config = Get-PSBarConfig -Force
if ($config.HostRole -ne 'Central') {
    throw "Run this script on the central host; this computer has HostRole '$($config.HostRole)'."
}
$endpoints = @($config.Endpoints)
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

$position = 0
foreach ($hostName in $ComputerName) {
    $position++
    $locationName = [string](@($endpoints | Where-Object { $_.HostName -eq $hostName }) | Select-Object -First 1).LocationName
    $result = [ordered]@{
        HostName = $hostName; Location = $locationName; Status = 'Skipped'; Counts = 0; Deliveries = 0
        FromUtc = $firstDay.AddHours(22).ToString($iso, $culture); ToUtc = $lastDay.AddHours(22).ToString($iso, $culture)
        AnomalyProduct = $null; AnomalyUtc = $null; Message = ''
    }

    try {
        # --- Only a location without counts, unless -Force ---
        $existing = Invoke-Command -ComputerName $hostName @remoteParameters -ScriptBlock {
            Import-Module -Name PSBar -ErrorAction Stop
            @(Get-PSBarStockCount -Last 1 -ErrorAction Stop).Count
        }
        if (($existing -gt 0) -and -not $Force) {
            $result.Message = "$hostName already has stock counts. Use -Force to add the demo history anyway."
            Write-Warning $result.Message
            [PSCustomObject]$result
            continue
        }

        # --- Simulate: per day the delivery (08:00), the sales, the count (22:00) ---
        $random        = New-Object -TypeName System.Random -ArgumentList ($Seed + $position)
        $locationScale = 1.0
        if ($position -gt 1) { $locationScale = 0.6 }
        $withAnomaly   = ($position -eq 1) -and ($null -ne $anomalyDate)

        $model = @{}
        foreach ($product in $products) {
            $base = 2.0
            if ($baseByCategory.ContainsKey([string]$product.Category)) { $base = $baseByCategory[[string]$product.Category] }
            $perDay = $base * $locationScale * (0.5 + $random.NextDouble())
            $model[[string]$product.Id] = @{
                PerDay = $perDay
                Stock  = [int][math]::Ceiling(([int]$product.MinStock) + (7 * $perDay))
            }
        }

        $counts     = New-Object -TypeName 'System.Collections.Generic.List[object]'
        $deliveries = New-Object -TypeName 'System.Collections.Generic.List[object]'
        for ($day = $firstDay; $day -le $lastDay; $day = $day.AddDays(1)) {
            $isWeekend = ($day.DayOfWeek -eq [DayOfWeek]::Saturday) -or ($day.DayOfWeek -eq [DayOfWeek]::Sunday)
            $lines = New-Object -TypeName 'System.Collections.Generic.List[object]'
            foreach ($product in $products) {
                $state    = $model[[string]$product.Id]
                $supplier = [string]$product.Supplier
                $packSize = [int]$product.PackSize

                # Weekly delivery, not on the first day (that count is the starting point).
                if (($day -gt $firstDay) -and $deliveryDay.ContainsKey($supplier) -and ($day.DayOfWeek -eq $deliveryDay[$supplier])) {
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

                # Sales of the day, with randomness, never more than the stock.
                $factor = 0.7 + (0.6 * $random.NextDouble())
                if ($isWeekend) { $factor *= $weekendFactor }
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
