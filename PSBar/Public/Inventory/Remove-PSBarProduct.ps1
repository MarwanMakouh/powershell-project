function Remove-PSBarProduct {
    <#
    .SYNOPSIS
        Removes a product from the central catalog, or deactivates it when it
        is in use.

    .DESCRIPTION
        A product that appears in a stock count or a delivery is NOT deleted:
        it is set to inactive, with a warning that explains why. Deleting it
        would break the history of those counts and deliveries, and the
        foreign keys would refuse it anyway. An inactive product is no longer
        offered for new counts, but the history stays complete.

        A product that was never used is really deleted.

        ConfirmImpact is High, so PowerShell always asks for confirmation;
        use -Confirm:$false to skip that in a script.

        Only on the central host, and only for the role Manager.

    .PARAMETER Id
        The Id (GUID) of the product. Also accepted from the pipeline.

    .EXAMPLE
        Remove-PSBarProduct -Id $id

        Asks for confirmation, then deletes or deactivates the product.

    .EXAMPLE
        Get-PSBarProduct -Name 'Test*' | Remove-PSBarProduct -WhatIf

        Shows for every test product whether it would be deleted or
        deactivated.

    .NOTES
        Role:     Manager.
        Runs on:  The central host.
        Changes:  Deletes or deactivates a Product row in the central
                  database.

        A deactivated product is activated again with Set-PSBarProduct
        -Active $true.

    .LINK
        about_PSBar
    #>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
    param (
        [Parameter(Mandatory = $true, ValueFromPipelineByPropertyName = $true)]
        [guid]$Id
    )

    begin {
        Assert-PSBarHostRole -HostRole Central -Reason 'The catalog is managed centrally.'
        Assert-PSBarPermission -Role Manager
    }

    process {
        $productId = $Id.ToString()
        $product = Get-PSBarProduct -Id $productId
        if ($null -eq $product) {
            Write-Error -Message "Product $productId does not exist." -Category ObjectNotFound -TargetObject $productId
            return
        }

        try {
            $countLines = [int](Invoke-PSBarQuery -As Scalar -SqlParameters @{ Id = $productId } `
                    -Query 'SELECT COUNT(*) FROM StockCountLine WHERE ProductId = @Id;')
            $deliveries = [int](Invoke-PSBarQuery -As Scalar -SqlParameters @{ Id = $productId } `
                    -Query 'SELECT COUNT(*) FROM Delivery WHERE ProductId = @Id;')
        }
        catch {
            Write-Error -Message "Could not check the use of product '$($product.Name)': $($_.Exception.Message)" -Category ReadError -TargetObject $productId
            return
        }

        $now = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture)

        if (($countLines + $deliveries) -gt 0) {
            if (-not $PSCmdlet.ShouldProcess($product.Name, 'Deactivate product (it is used in stock counts or deliveries)')) {
                return
            }
            $null = Invoke-PSBarQuery -As NonQuery -SqlParameters @{ Id = $productId; UpdatedUtc = $now } `
                -Query 'UPDATE Product SET Active = 0, UpdatedUtc = @UpdatedUtc WHERE Id = @Id;'
            Write-Warning ("Product '$($product.Name)' is used in $countLines stock count line(s) and $deliveries delivery(ies), " +
                           'so it was not deleted but set to inactive. Deleting it would break the history of those counts ' +
                           'and deliveries. Use Set-PSBarProduct -Active $true to reactivate it.')
            Write-PSBarLog -Message "Deactivated product '$($product.Name)' ($productId) instead of deleting it: it is in use." -Level Info
            return
        }

        if (-not $PSCmdlet.ShouldProcess($product.Name, 'Delete product')) {
            return
        }
        $null = Invoke-PSBarQuery -As NonQuery -SqlParameters @{ Id = $productId } `
            -Query 'DELETE FROM Product WHERE Id = @Id;'
        Write-PSBarLog -Message "Deleted product '$($product.Name)' ($productId)." -Level Info
    }
}
