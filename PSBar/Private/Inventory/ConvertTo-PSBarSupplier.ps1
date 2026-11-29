function ConvertTo-PSBarSupplier {
    <#
    .SYNOPSIS
        Converts a Supplier database row to a PSBar.Supplier object.

    .DESCRIPTION
        Gives every supplier object the same properties, the same types and
        the type name PSBar.Supplier, whatever query it came from.

    .PARAMETER Row
        A row from the Supplier table.

    .EXAMPLE
        Invoke-PSBarQuery -Query 'SELECT * FROM Supplier;' | ConvertTo-PSBarSupplier
    #>
    [CmdletBinding()]
    [OutputType('PSBar.Supplier')]
    param (
        [Parameter(Mandatory = $true, ValueFromPipeline = $true)]
        [ValidateNotNull()]
        [object]$Row
    )

    process {
        [PSCustomObject]@{
            PSTypeName   = 'PSBar.Supplier'
            Id           = [string]$Row.Id
            Name         = [string]$Row.Name
            Email        = $Row.Email
            LeadTimeDays = [int]$Row.LeadTimeDays
            ReviewDays   = [int]$Row.ReviewDays
        }
    }
}
