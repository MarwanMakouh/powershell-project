function Get-PSBarOrderProposal {
    <#
    .SYNOPSIS
        Proposes what to order per product and location.

    .DESCRIPTION
        Runs on the central host and needs the Manager role; it only reads.
        For every active product at every location (or the ones in -Location
        and -Supplier) it combines:

          - the current stock, from Get-PSBarStock
          - the average consumption per day over the last -Days days, and the
            expected consumption until the next delivery with the planned
            activities, from Get-PSBarForecast (version 1.1.0)
          - the lead time (LeadTimeDays) and order frequency (ReviewDays) of
            the supplier of the product
          - the safety stock (MinStock) and pack size (PackSize) of the product

        and computes the quantity with Measure-PSBarOrderQuantity (see there
        for the formula and the Reason values: Consumption, BelowMinimum,
        Sufficient, NoHistory, Activity).

        Activities: when an activity is planned in the order period of a
        product (LeadTimeDays + ReviewDays from now) at its location, or for
        all locations, the expected consumption with the activity factors
        replaces AvgPerDay x the days. Reason becomes 'Activity' when that
        orders more packs. Without planned activities the proposal is exactly
        the same as without the activity calendar.

        Skipped:
          - inactive products, always
          - a product that was never counted at a location: without a current
            stock nothing can be proposed. One warning per location, starting
            with 'NotCounted', names these products.
          - a product without a supplier: it cannot be ordered. One warning,
            starting with 'NoSupplier', names these products.

        By default only lines with an OrderQuantity above 0 are returned;
        -IncludeZero also returns the products that need nothing.

        Returns one PSBar.OrderLine object per line, sorted by supplier, then
        location, then product: Location, Supplier, Product, CurrentStock,
        AvgPerDay, TargetStock, PackSize, Packs, OrderQuantity and Reason.
        Also there: PlannedActivities (the names of the activities in the
        order period, separated by commas; empty without activities) and
        ExpectedConsumption (empty without activities), and, for
        Export-PSBarOrderProposal and
        Send-PSBarOrderProposal: Needed, MinStock, LeadTimeDays, ReviewDays,
        SupplierEmail, LocationId, ProductId and SupplierId.

    .PARAMETER Location
        Names of the locations, wildcards allowed. Omitted: every location.

    .PARAMETER Supplier
        Names of the suppliers, wildcards allowed. Omitted: every supplier.

    .PARAMETER Days
        Window for the consumption, in days back (1-3650). Default: 28.

    .PARAMETER IncludeZero
        Also return the lines with an OrderQuantity of 0.

    .EXAMPLE
        Get-PSBarOrderProposal

        Shows what to order for every location, per supplier.

    .EXAMPLE
        Get-PSBarOrderProposal -Supplier 'Brouwerij*' -Location 'Cafetaria' -IncludeZero

        Shows every active product of the breweries at the cafetaria, also
        the ones that need nothing, with the reason.

    .NOTES
        Role:     Manager.
        Runs on:  The central host.
        Changes:  Nothing, it only reads.

        The proposal is as recent as the last sync. Run Sync-PSBarData
        first, as the nightly run (Invoke-PSBarScheduledRun) does.

    .LINK
        about_PSBar
    #>
    [CmdletBinding()]
    [OutputType('PSBar.OrderLine')]
    param (
        [ValidateNotNullOrEmpty()]
        [SupportsWildcards()]
        [string[]]$Location,

        [ValidateNotNullOrEmpty()]
        [SupportsWildcards()]
        [string[]]$Supplier,

        [ValidateRange(1, 3650)]
        [int]$Days = 28,

        [switch]$IncludeZero
    )

    Assert-PSBarHostRole -HostRole Central -Reason 'The order proposal is made from the synchronized data on the central host.'
    Assert-PSBarPermission -Role Manager

    # --- Locations, products and suppliers ------------------------------------------------
    try {
        $locations = @(Invoke-PSBarQuery -Query 'SELECT Id, Name FROM Location ORDER BY Name;' -ErrorAction Stop)
        $products  = @(Invoke-PSBarQuery -ErrorAction Stop -Query @'
SELECT p.Id, p.Name, p.PackSize, p.MinStock, p.SupplierId,
       s.Name AS SupplierName, s.Email AS SupplierEmail, s.LeadTimeDays, s.ReviewDays
  FROM Product p
  LEFT JOIN Supplier s ON s.Id = p.SupplierId
 WHERE p.Active = 1;
'@)
    }
    catch {
        throw "Could not read the locations and products: $($_.Exception.Message)"
    }

    if ($PSBoundParameters.ContainsKey('Location')) {
        $locations = @($locations | Where-Object {
                $name = [string]$_.Name
                @($Location | Where-Object { $name -like $_ }).Count -gt 0
            })
        if ($locations.Count -eq 0) {
            Write-Warning "No location matches '$($Location -join "', '")'."
            return
        }
    }

    $noSupplier = @($products | Where-Object { [string]::IsNullOrEmpty([string]$_.SupplierName) } | ForEach-Object { [string]$_.Name } | Sort-Object)
    $products   = @($products | Where-Object { -not [string]::IsNullOrEmpty([string]$_.SupplierName) })
    if ($PSBoundParameters.ContainsKey('Supplier')) {
        $products = @($products | Where-Object {
                $name = [string]$_.SupplierName
                @($Supplier | Where-Object { $name -like $_ }).Count -gt 0
            })
        if ($products.Count -eq 0) {
            Write-Warning "No active product of a supplier that matches '$($Supplier -join "', '")'."
            return
        }
    }
    elseif ($noSupplier.Count -gt 0) {
        Write-Warning "NoSupplier: $($noSupplier.Count) active product(s) have no supplier and are skipped: $($noSupplier -join ', ')."
    }
    $productById = @{}
    foreach ($product in $products) { $productById[[string]$product.Id] = $product }

    # --- Current stock and consumption ------------------------------------------------------
    # Get-PSBarStock warns about products that were never counted; this
    # function gives its own NotCounted warning instead.
    $stock = @(Get-PSBarStock -ErrorAction Stop -WarningAction SilentlyContinue)
    # The forecast gives the average per day (Get-PSBarConsumption over -Days
    # days) and the expected consumption over the order period of every
    # product, with the planned activities.
    $forecastParameters = @{ ConsumptionDays = $Days; ErrorAction = 'Stop' }
    if ($PSBoundParameters.ContainsKey('Location')) { $forecastParameters['Location'] = $Location }
    $averages  = @{}
    $forecasts = @{}
    foreach ($row in @(Get-PSBarForecast @forecastParameters)) {
        $key = "$($row.LocationId)|$($row.ProductId)".ToLowerInvariant()
        $averages[$key]  = $row.AvgPerDay
        $forecasts[$key] = $row
    }

    # --- One line per product and location ---------------------------------------------------
    $lines = New-Object -TypeName 'System.Collections.Generic.List[object]'
    foreach ($site in $locations) {
        $locationId   = [string]$site.Id
        $locationName = [string]$site.Name
        $notCounted   = New-Object -TypeName 'System.Collections.Generic.List[string]'

        foreach ($row in @($stock | Where-Object { $_.Location -eq $locationName })) {
            $product = $productById[[string]$row.ProductId]
            if ($null -eq $product) { continue }   # inactive, no supplier or another supplier

            if ($null -eq $row.CurrentStock) {
                $notCounted.Add([string]$product.Name)
                continue
            }

            $key = "$locationId|$($product.Id)".ToLowerInvariant()
            $average = $null
            if ($averages.ContainsKey($key)) { $average = $averages[$key] }

            $quantityParameters = @{
                AvgPerDay    = $average
                LeadTimeDays = [int]$product.LeadTimeDays
                ReviewDays   = [int]$product.ReviewDays
                MinStock     = [int]$product.MinStock
                CurrentStock = [math]::Max(0, [int]$row.CurrentStock)
                PackSize     = [int]$product.PackSize
            }
            # Only with planned activities: without them the calculation stays
            # exactly the one of version 1.0.0.
            $planned  = @()
            $expected = $null
            $forecast = $forecasts[$key]
            if (($null -ne $forecast) -and (@($forecast.PlannedActivities).Count -gt 0) -and ($null -ne $forecast.ExpectedConsumption)) {
                $planned  = @($forecast.PlannedActivities)
                $expected = [double]$forecast.ExpectedConsumption
                $quantityParameters['ExpectedConsumption'] = $expected
            }
            $quantity = Measure-PSBarOrderQuantity @quantityParameters
            if (($quantity.OrderQuantity -le 0) -and -not $IncludeZero) { continue }

            $lines.Add([PSCustomObject]@{
                    PSTypeName    = 'PSBar.OrderLine'
                    Location      = $locationName
                    Supplier      = [string]$product.SupplierName
                    Product       = [string]$product.Name
                    CurrentStock  = [int]$row.CurrentStock
                    AvgPerDay     = $average
                    TargetStock   = $quantity.TargetStock
                    PackSize      = [int]$product.PackSize
                    Packs         = $quantity.Packs
                    OrderQuantity = $quantity.OrderQuantity
                    Reason        = $quantity.Reason
                    PlannedActivities   = ($planned -join ', ')
                    ExpectedConsumption = $expected
                    Needed        = $quantity.Needed
                    MinStock      = [int]$product.MinStock
                    LeadTimeDays  = [int]$product.LeadTimeDays
                    ReviewDays    = [int]$product.ReviewDays
                    SupplierEmail = [string]$product.SupplierEmail
                    LocationId    = $locationId
                    ProductId     = [string]$product.Id
                    SupplierId    = [string]$product.SupplierId
                })
        }

        if ($notCounted.Count -gt 0) {
            Write-Warning ("NotCounted: $($notCounted.Count) product(s) at '$locationName' were never counted, so there is no " +
                           "current stock to propose from; they are skipped: $(@($notCounted | Sort-Object) -join ', ').")
        }
    }

    Write-PSBarLog -Message "Get-PSBarOrderProposal: $($lines.Count) line(s), $(@($lines | Where-Object { $_.OrderQuantity -gt 0 }).Count) to order." -Level Info
    $lines | Sort-Object -Property Supplier, Location, Product
}
