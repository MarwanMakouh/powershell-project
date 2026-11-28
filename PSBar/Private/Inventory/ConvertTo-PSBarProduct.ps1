function ConvertTo-PSBarProduct {
    <#
    .SYNOPSIS
        Converts a Product database row to a PSBar.Product object.

    .DESCRIPTION
        Expects the columns of Product plus SupplierName (from a join with
        Supplier). Gives every product object the same properties, types and
        the type name PSBar.Product.

    .PARAMETER Row
        A row from the Product query in Get-PSBarProduct.

    .EXAMPLE
        Invoke-PSBarQuery -Query $productQuery | ConvertTo-PSBarProduct
    #>
    [CmdletBinding()]
    [OutputType('PSBar.Product')]
    param (
        [Parameter(Mandatory = $true, ValueFromPipeline = $true)]
        [ValidateNotNull()]
        [object]$Row
    )

    process {
        [PSCustomObject]@{
            PSTypeName = 'PSBar.Product'
            Id         = [string]$Row.Id
            Name       = [string]$Row.Name
            Category   = [string]$Row.Category
            Supplier   = $Row.SupplierName
            SupplierId = $Row.SupplierId
            PackSize   = [int]$Row.PackSize
            MinStock   = [int]$Row.MinStock
            Active     = ([int]$Row.Active -eq 1)
            UpdatedUtc = [string]$Row.UpdatedUtc
        }
    }
}
