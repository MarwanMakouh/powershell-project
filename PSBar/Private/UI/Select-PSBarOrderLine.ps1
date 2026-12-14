function Select-PSBarOrderLine {
    <#
    .SYNOPSIS
        Filters lines of the order proposal on supplier and location.

    .DESCRIPTION
        A pure function for the tab Bestellen, with its own tests. The tab
        fetches the whole proposal once, in the background, and the two
        drop-down lists only filter what is already there, without asking
        the database again.

          - 'Alle', an empty value or $null: no filter on that field
          - otherwise: only lines whose Supplier (or Location) is equal to
            the value, case-insensitive, like Windows compares names

        The order of the lines stays as it was.

    .PARAMETER Line
        The PSBar.OrderLine objects of Get-PSBarOrderProposal.

    .PARAMETER Supplier
        The supplier to keep, or 'Alle'.

    .PARAMETER Location
        The location to keep, or 'Alle'.

    .EXAMPLE
        Select-PSBarOrderLine -Line $lines -Supplier 'Brouwerij Het Anker' -Location 'Alle'
    #>
    [CmdletBinding()]
    [OutputType([System.Object])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [AllowNull()]
        [object[]]$Line,

        [AllowNull()]
        [AllowEmptyString()]
        [string]$Supplier = 'Alle',

        [AllowNull()]
        [AllowEmptyString()]
        [string]$Location = 'Alle'
    )

    $allSuppliers = [string]::IsNullOrWhiteSpace($Supplier) -or ($Supplier -eq 'Alle')
    $allLocations = [string]::IsNullOrWhiteSpace($Location) -or ($Location -eq 'Alle')
    foreach ($item in @($Line)) {
        if ($null -eq $item) { continue }
        if ((-not $allSuppliers) -and -not ([string]$item.Supplier -ieq $Supplier)) { continue }
        if ((-not $allLocations) -and -not ([string]$item.Location -ieq $Location)) { continue }
        $item
    }
}
