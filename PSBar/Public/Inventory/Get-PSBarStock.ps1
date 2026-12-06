function Get-PSBarStock {
    <#
    .SYNOPSIS
        Returns the current stock per product.

    .DESCRIPTION
        Current stock = the quantity of the last stock count of the product
        plus all deliveries of that product after that count. A delivery at
        or before the moment of the count is assumed to be included in the
        count.

        "The last count of the product" is the newest count that contains
        the product: a product skipped in the newest count keeps the
        quantity of the count before.

        A product that was never counted gets an EMPTY CurrentStock (and an
        empty BelowMinimum), not 0, and a warning: 0 would mean the product
        is sold out, while in fact its stock is unknown.

        One PSBar.Stock object per active product, with Location, Product,
        Category, LastCountUtc, LastCountQuantity, DeliveredSince,
        CurrentStock, MinStock, BelowMinimum and ProductId.

        On an endpoint: the stock of this location. On the central host: the
        stock of every location (from the synchronized data), or of the
        locations matching -Location.

        Needs the role Teller.

    .PARAMETER Location
        Central host only: name of a location, wildcards allowed.

    .PARAMETER BelowMinimum
        Return only products whose current stock is below MinStock.
        Products without a count are not returned (their stock is unknown),
        but they are still mentioned in the warning.

    .EXAMPLE
        Get-PSBarStock | Format-Table Product, CurrentStock, MinStock, BelowMinimum

        Shows the stock of this endpoint.

    .EXAMPLE
        Get-PSBarStock -Location 'Cafetaria' -BelowMinimum

        On the central host: the products of the cafetaria that need ordering.

    .NOTES
        Role:     Teller.
        Runs on:  The central host or a bar location.
        Changes:  Nothing, it only reads.

        On the central host the stock is as recent as the last sync of the
        location (LastSyncUtc in Test-PSBarEndpoint).

    .LINK
        about_PSBar
    #>
    [CmdletBinding()]
    [OutputType('PSBar.Stock')]
    param (
        [ValidateNotNullOrEmpty()]
        [SupportsWildcards()]
        [string]$Location,

        [switch]$BelowMinimum
    )

    Assert-PSBarPermission -Role Teller
    $config = Get-PSBarConfig -ErrorAction Stop

    # --- Which locations ---
    if ($config.HostRole -eq 'Endpoint') {
        if ($PSBoundParameters.ContainsKey('Location')) {
            throw '-Location can only be used on the central host. An endpoint only has its own stock.'
        }
        $locations = @([PSCustomObject]@{ Id = [string]$config.LocationId; Name = [string]$config.LocationName })
    }
    else {
        $locations = @(Invoke-PSBarQuery -Query 'SELECT Id, Name FROM Location ORDER BY Name;')
        if ($PSBoundParameters.ContainsKey('Location')) {
            $locations = @($locations | Where-Object { $_.Name -like $Location })
            if ($locations.Count -eq 0) {
                Write-Warning "No location matches '$Location'."
                return
            }
        }
    }

    # Per active product: the newest count that contains it, and the sum of
    # the deliveries after that count. Every value is a parameter.
    $stockQuery = @'
SELECT p.Id AS ProductId, p.Name AS ProductName, p.Category, p.MinStock,
       lc.CountedUtc AS LastCountUtc, lc.Quantity AS LastCountQuantity,
       (SELECT COALESCE(SUM(d.Quantity), 0)
          FROM Delivery d
         WHERE d.LocationId = @LocationId
           AND d.ProductId = p.Id
           AND d.DeliveredUtc > lc.CountedUtc) AS DeliveredSince
FROM Product p
LEFT JOIN (
    SELECT l.ProductId, c.CountedUtc, l.Quantity
      FROM StockCountLine l
      JOIN StockCount c ON c.Id = l.CountId
     WHERE c.LocationId = @LocationId
       AND c.CountedUtc = (SELECT MAX(c2.CountedUtc)
                             FROM StockCount c2
                             JOIN StockCountLine l2 ON l2.CountId = c2.Id
                            WHERE c2.LocationId = @LocationId
                              AND l2.ProductId = l.ProductId)
) lc ON lc.ProductId = p.Id
WHERE p.Active = 1
ORDER BY p.Category, p.Name;
'@

    foreach ($site in $locations) {
        $rows = @(Invoke-PSBarQuery -Query $stockQuery -SqlParameters @{ LocationId = [string]$site.Id })
        $neverCounted = New-Object -TypeName 'System.Collections.Generic.List[string]'

        foreach ($row in $rows) {
            $minStock = [int]$row.MinStock
            if ($null -eq $row.LastCountUtc) {
                # Unknown, not zero: see the help.
                $neverCounted.Add([string]$row.ProductName)
                $lastCountQuantity = $null
                $deliveredSince    = $null
                $currentStock      = $null
                $isBelowMinimum    = $null
            }
            else {
                $lastCountQuantity = [int]$row.LastCountQuantity
                $deliveredSince    = [int]$row.DeliveredSince
                $currentStock      = $lastCountQuantity + $deliveredSince
                $isBelowMinimum    = ($currentStock -lt $minStock)
            }

            if ($BelowMinimum -and ($isBelowMinimum -ne $true)) {
                continue
            }

            [PSCustomObject]@{
                PSTypeName        = 'PSBar.Stock'
                Location          = [string]$site.Name
                Product           = [string]$row.ProductName
                Category          = [string]$row.Category
                LastCountUtc      = $row.LastCountUtc
                LastCountQuantity = $lastCountQuantity
                DeliveredSince    = $deliveredSince
                CurrentStock      = $currentStock
                MinStock          = $minStock
                BelowMinimum      = $isBelowMinimum
                ProductId         = [string]$row.ProductId
            }
        }

        if ($neverCounted.Count -gt 0) {
            Write-Warning ("$($neverCounted.Count) product(s) at '$($site.Name)' were never counted, so their stock is unknown " +
                           "(empty, not 0): $($neverCounted -join ', '). Count them with New-PSBarStockCount.")
        }
    }
}
