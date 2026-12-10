function Get-PSBarCatalog {
    <#
    .SYNOPSIS
        Returns the catalog that the central host sends to one endpoint.

    .DESCRIPTION
        Returns one PSBar.Catalog object with:
          LocationId    the endpoint the catalog is for
          GeneratedUtc  when the catalog was made (UTC, ISO 8601)
          Location      a list with only the Location row of that endpoint
          Suppliers     all suppliers
          Products      all products, also inactive ones, so the endpoint
                        learns that a product is no longer used
          ActivityTypes all activity types
          Activities    the activities of that location and the activities
                        for all locations (LocationId empty). An endpoint
                        only knows its own Location row, so an activity of
                        another location would break its foreign key.

        The object only contains plain values, so it survives PowerShell
        Remoting unchanged. The endpoint imports it with Import-PSBarCatalog.

        Only on the central host, and only for the role Manager.

    .PARAMETER LocationId
        The Id (GUID) of the endpoint's location. Also accepted from the
        pipeline.

    .EXAMPLE
        $catalog = Get-PSBarCatalog -LocationId $locationId
        Invoke-Command -ComputerName PSBAR-CAFE -ScriptBlock { Import-PSBarCatalog -Catalog $using:catalog }

        Sends the catalog to PSBAR-CAFE and imports it there.

    .EXAMPLE
        (Get-PSBarCatalog -LocationId $locationId).Products | Format-Table Name, Category, Active

        Shows which products the endpoint will receive.

    .NOTES
        Role:     Manager.
        Runs on:  The central host.
        Changes:  Nothing, it only reads.

        Sync-PSBarData and Install-PSBar send the catalog themselves; call
        this only to look at it or to send it by hand.

    .LINK
        about_PSBar
    #>
    [CmdletBinding()]
    [OutputType('PSBar.Catalog')]
    param (
        [Parameter(Mandatory = $true, ValueFromPipelineByPropertyName = $true)]
        [guid]$LocationId
    )

    begin {
        Assert-PSBarHostRole -HostRole Central -Reason 'The catalog is managed on the central host and sent from there.'
        Assert-PSBarPermission -Role Manager
    }

    process {
        $locationKey = $LocationId.ToString()

        $location = @(
            Invoke-PSBarQuery -Query 'SELECT Id, Name, HostName, Active FROM Location WHERE Id = @Id;' -SqlParameters @{ Id = $locationKey } |
                Select-Object -Property Id, Name, HostName, Active
        )
        if ($location.Count -eq 0) {
            throw "Location $locationKey does not exist on the central host."
        }

        $suppliers = @(
            Invoke-PSBarQuery -Query 'SELECT Id, Name, Email, LeadTimeDays, ReviewDays FROM Supplier ORDER BY Name;' |
                Select-Object -Property Id, Name, Email, LeadTimeDays, ReviewDays
        )

        # Also inactive products: the endpoint must learn that they are inactive.
        $products = @(
            Invoke-PSBarQuery -Query 'SELECT Id, Name, Category, SupplierId, PackSize, MinStock, Active, UpdatedUtc FROM Product ORDER BY Name;' |
                Select-Object -Property Id, Name, Category, SupplierId, PackSize, MinStock, Active, UpdatedUtc
        )

        $activityTypes = @(
            Invoke-PSBarQuery -Query 'SELECT Id, Name, DefaultFactor FROM ActivityType ORDER BY Name;' |
                Select-Object -Property Id, Name, DefaultFactor
        )
        $activities = @(
            Invoke-PSBarQuery -SqlParameters @{ LocationId = $locationKey } -Query @'
SELECT Id, ActivityTypeId, LocationId, Name, StartUtc, EndUtc, Notes
  FROM Activity
 WHERE LocationId = @LocationId OR LocationId IS NULL
 ORDER BY StartUtc, Name;
'@ | Select-Object -Property Id, ActivityTypeId, LocationId, Name, StartUtc, EndUtc, Notes
        )

        Write-Verbose ("Catalog for location $locationKey`: $($suppliers.Count) supplier(s), $($products.Count) product(s), " +
                       "$($activityTypes.Count) activity type(s), $($activities.Count) activity(ies).")

        [PSCustomObject]@{
            PSTypeName   = 'PSBar.Catalog'
            LocationId   = $locationKey
            GeneratedUtc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture)
            Location     = $location
            Suppliers     = $suppliers
            Products      = $products
            ActivityTypes = $activityTypes
            Activities    = $activities
        }
    }
}
