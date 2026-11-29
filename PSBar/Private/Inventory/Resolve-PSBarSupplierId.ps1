function Resolve-PSBarSupplierId {
    <#
    .SYNOPSIS
        Returns the Id of a supplier, given its name.

    .DESCRIPTION
        The name is compared case-insensitively. Throws an error when no
        supplier with that name exists.

    .PARAMETER Name
        The exact name of an existing supplier.

    .EXAMPLE
        Resolve-PSBarSupplierId -Name 'Brouwerij Het Anker'

        Returns the GUID of that supplier.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Name
    )

    $supplierId = Invoke-PSBarQuery -As Scalar `
        -Query 'SELECT Id FROM Supplier WHERE Name = @Name COLLATE NOCASE;' `
        -SqlParameters @{ Name = $Name }
    if ($null -eq $supplierId) {
        throw "Supplier '$Name' does not exist. Create it first with New-PSBarSupplier."
    }
    return [string]$supplierId
}
