function Add-PSBarDelivery {
    <#
    .SYNOPSIS
        Registers a delivery on this endpoint.

    .DESCRIPTION
        Saves one Delivery row per delivered product: which product, how many
        units, when, and by whom. SyncedUtc stays empty until the central host
        has pulled the delivery.

        Works from the pipeline, for example from a CSV file with the columns
        ProductName (or ProductId), Quantity and optionally DeliveredUtc:
          Import-Csv .\levering.csv | Add-PSBarDelivery
        Every row is a separate delivery: a wrong row gives an error for that
        row, the other rows are still saved.

        DeliveredUtc: a local time (for example from Get-Date) is converted to
        UTC. A time without a time zone, as in a CSV file, is taken as UTC,
        like the name of the parameter says. A delivery more than 5 minutes
        in the future is refused.

        Only on an endpoint, and only for the role Teller.

    .PARAMETER ProductName
        Name of the delivered product. Case-insensitive.

    .PARAMETER ProductId
        Id (GUID) of the delivered product. Used instead of ProductName when
        both are given.

    .PARAMETER Quantity
        Number of delivered units, 1 to 10000.

    .PARAMETER DeliveredUtc
        When the delivery arrived. Default: now.

    .EXAMPLE
        Add-PSBarDelivery -ProductName 'Leffe Blond 33cl' -Quantity 24

        Registers a delivery of 24 units, now.

    .EXAMPLE
        Import-Csv .\levering.csv | Add-PSBarDelivery -WhatIf

        Shows which deliveries from the CSV file would be registered.

    .NOTES
        Role:     Teller.
        Runs on:  A bar location.
        Changes:  Adds Delivery rows to the local database.

        PSBar cannot remove a delivery. A wrong delivery is corrected by
        the next stock count: the stock is the last count plus the
        deliveries after it.

    .LINK
        about_PSBar
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType('PSBar.Delivery')]
    param (
        [Parameter(ValueFromPipelineByPropertyName = $true)]
        [AllowEmptyString()]
        [string]$ProductName,

        [Parameter(ValueFromPipelineByPropertyName = $true)]
        [AllowEmptyString()]
        [string]$ProductId,

        [Parameter(Mandatory = $true, ValueFromPipelineByPropertyName = $true)]
        [ValidateRange(1, 10000)]
        [int]$Quantity,

        [Parameter(ValueFromPipelineByPropertyName = $true)]
        [datetime]$DeliveredUtc = [DateTime]::UtcNow
    )

    begin {
        Assert-PSBarHostRole -HostRole Endpoint -Reason 'A delivery is registered at the bar location.'
        Assert-PSBarPermission -Role Teller

        $config       = Get-PSBarConfig -ErrorAction Stop
        $locationId   = [string]$config.LocationId
        $registeredBy = '{0}\{1}' -f [Environment]::UserDomainName, [Environment]::UserName

        # All products once; hashtable keys are case-insensitive.
        $productById   = @{}
        $productByName = @{}
        foreach ($product in @(Get-PSBarProduct -IncludeInactive)) {
            $productById[$product.Id]     = $product
            $productByName[$product.Name] = $product
        }
    }

    process {
        # --- Product ---
        $product = $null
        if (-not [string]::IsNullOrWhiteSpace($ProductId)) {
            $product = $productById[$ProductId.Trim()]
            $productText = "Id '$ProductId'"
        }
        elseif (-not [string]::IsNullOrWhiteSpace($ProductName)) {
            $product = $productByName[$ProductName.Trim()]
            $productText = "'$ProductName'"
        }
        else {
            Write-Error -Message 'No ProductName or ProductId given for this delivery.' -Category InvalidArgument
            return
        }
        if ($null -eq $product) {
            Write-Error -Message "No product $productText exists in the catalog of this endpoint." -Category ObjectNotFound -TargetObject $productText
            return
        }
        if (-not $product.Active) {
            Write-Error -Message "Product '$($product.Name)' is inactive; deliveries cannot be registered for it." -Category InvalidOperation -TargetObject $product.Name
            return
        }

        # --- Time in UTC ---
        if ($DeliveredUtc.Kind -eq [DateTimeKind]::Local) {
            $deliveredAt = $DeliveredUtc.ToUniversalTime()
        }
        else {
            $deliveredAt = [DateTime]::SpecifyKind($DeliveredUtc, [DateTimeKind]::Utc)
        }
        if ($deliveredAt -gt [DateTime]::UtcNow.AddMinutes(5)) {
            Write-Error -Message "DeliveredUtc $($deliveredAt.ToString('u')) is in the future." -Category InvalidArgument -TargetObject $deliveredAt
            return
        }
        $deliveredText = $deliveredAt.ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture)

        if (-not $PSCmdlet.ShouldProcess("$Quantity x $($product.Name)", 'Register delivery')) {
            return
        }

        # --- Save ---
        $deliveryId = [guid]::NewGuid().ToString()
        try {
            $null = Invoke-PSBarQuery -As NonQuery `
                -Query @'
INSERT INTO Delivery (Id, LocationId, ProductId, Quantity, DeliveredUtc, RegisteredBy, SyncedUtc)
VALUES (@Id, @LocationId, @ProductId, @Quantity, @DeliveredUtc, @RegisteredBy, NULL);
'@ `
                -SqlParameters @{
                    Id           = $deliveryId
                    LocationId   = $locationId
                    ProductId    = $product.Id
                    Quantity     = $Quantity
                    DeliveredUtc = $deliveredText
                    RegisteredBy = $registeredBy
                }
        }
        catch {
            Write-Error -Message "Could not register the delivery of '$($product.Name)': $($_.Exception.Message)" -Category WriteError -TargetObject $product.Name
            return
        }

        Write-PSBarLog -Message "Registered delivery $deliveryId`: $Quantity x '$($product.Name)' by $registeredBy." -Level Info

        [PSCustomObject]@{
            PSTypeName   = 'PSBar.Delivery'
            Id           = $deliveryId
            Product      = $product.Name
            ProductId    = $product.Id
            Quantity     = $Quantity
            DeliveredUtc = $deliveredText
            RegisteredBy = $registeredBy
            Location     = [string]$config.LocationName
        }
    }
}
