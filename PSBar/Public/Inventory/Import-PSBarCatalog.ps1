function Import-PSBarCatalog {
    <#
    .SYNOPSIS
        Writes a catalog from the central host into the endpoint database.

    .DESCRIPTION
        Takes the object from Get-PSBarCatalog and writes it into the local
        database, all in one transaction: the catalog is imported completely,
        or not at all.

        Order, because of the foreign keys: first Location and Suppliers,
        then Products (a product refers to its supplier).

        Every row is inserted when it is new, and otherwise updated in place
        (see Invoke-PSBarUpsert). It is never written with INSERT OR REPLACE:
        REPLACE deletes the existing row first, which the foreign keys refuse
        as soon as a stock count refers to the product. A row whose values
        did not change is not touched at all.

        Returns one summary line per type (Location, Supplier, Product) with
        the number of rows inserted, updated and unchanged.

        Only on an endpoint, only for the role Manager, and only for a
        catalog made for this endpoint's LocationId.

    .PARAMETER Catalog
        The catalog object from Get-PSBarCatalog. Also accepted from the
        pipeline, also after PowerShell Remoting.

    .EXAMPLE
        Import-PSBarCatalog -Catalog $catalog

        Imports the catalog and shows how many rows were inserted and updated.

    .EXAMPLE
        Invoke-Command -ComputerName PSBAR-CAFE -ScriptBlock { Import-PSBarCatalog -Catalog $using:catalog -WhatIf }

        Shows on PSBAR-CAFE what would be imported, without changing anything.

    .NOTES
        Role:     Manager.
        Runs on:  A bar location.
        Changes:  The Location, Supplier and Product rows of the local
                  database.

        Normally called by Sync-PSBarData and Install-PSBar, not by hand.

    .LINK
        about_PSBar
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true, ValueFromPipeline = $true)]
        [ValidateNotNull()]
        [object]$Catalog
    )

    begin {
        Assert-PSBarHostRole -HostRole Endpoint -Reason 'The catalog is imported on an endpoint; it is managed on the central host.'
        Assert-PSBarPermission -Role Manager
    }

    process {
        # --- Check the catalog --------------------------------------------------------
        foreach ($property in 'LocationId', 'Location', 'Suppliers', 'Products') {
            if ($null -eq $Catalog.PSObject.Properties[$property]) {
                throw "The catalog has no '$property' property. Create it on the central host with Get-PSBarCatalog."
            }
        }

        $config = Get-PSBarConfig -ErrorAction Stop
        if ([string]$Catalog.LocationId -ne [string]$config.LocationId) {
            throw ("This catalog is for location $($Catalog.LocationId), but this endpoint is location " +
                   "$($config.LocationId) (LocationId in the configuration). Nothing was imported.")
        }

        $catalogLocations = @($Catalog.Location)
        $catalogSuppliers = @($Catalog.Suppliers)
        $catalogProducts  = @($Catalog.Products)

        $target = "$($catalogSuppliers.Count) supplier(s) and $($catalogProducts.Count) product(s)"
        if (-not $PSCmdlet.ShouldProcess($target, 'Import catalog')) {
            return
        }

        # --- Write everything in one transaction -------------------------------------
        $summary = Invoke-PSBarTransaction -ScriptBlock {
            param ($connection)

            $counts = @{}
            foreach ($type in 'Location', 'Supplier', 'Product') {
                $counts[$type] = @{ Inserted = 0; Updated = 0; Unchanged = 0 }
            }

            # 1. Location and suppliers: products refer to suppliers.
            foreach ($row in $catalogLocations) {
                $outcome = Invoke-PSBarUpsert -SQLiteConnection $connection -Table Location -SqlParameters @{
                    Id       = [string]$row.Id
                    Name     = [string]$row.Name
                    HostName = [string]$row.HostName
                    Active   = [int]$row.Active
                }
                $counts['Location'][$outcome]++
            }
            foreach ($row in $catalogSuppliers) {
                $outcome = Invoke-PSBarUpsert -SQLiteConnection $connection -Table Supplier -SqlParameters @{
                    Id           = [string]$row.Id
                    Name         = [string]$row.Name
                    Email        = (ConvertTo-PSBarDbValue -Value $row.Email)
                    LeadTimeDays = [int]$row.LeadTimeDays
                    ReviewDays   = [int]$row.ReviewDays
                }
                $counts['Supplier'][$outcome]++
            }

            # 2. Products.
            foreach ($row in $catalogProducts) {
                $outcome = Invoke-PSBarUpsert -SQLiteConnection $connection -Table Product -SqlParameters @{
                    Id         = [string]$row.Id
                    Name       = [string]$row.Name
                    Category   = [string]$row.Category
                    SupplierId = (ConvertTo-PSBarDbValue -Value $row.SupplierId)
                    PackSize   = [int]$row.PackSize
                    MinStock   = [int]$row.MinStock
                    Active     = [int]$row.Active
                    UpdatedUtc = [string]$row.UpdatedUtc
                }
                $counts['Product'][$outcome]++
            }

            foreach ($type in 'Location', 'Supplier', 'Product') {
                [PSCustomObject]@{
                    PSTypeName = 'PSBar.CatalogImportResult'
                    Type       = $type
                    Inserted   = $counts[$type].Inserted
                    Updated    = $counts[$type].Updated
                    Unchanged  = $counts[$type].Unchanged
                }
            }
        }

        $summaryText = ($summary | ForEach-Object { "$($_.Type): $($_.Inserted) inserted, $($_.Updated) updated" }) -join '; '
        Write-PSBarLog -Message "Imported catalog generated at $($Catalog.GeneratedUtc). $summaryText." -Level Info
        $summary
    }
}
