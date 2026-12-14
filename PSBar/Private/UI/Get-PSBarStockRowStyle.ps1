function Get-PSBarStockRowStyle {
    <#
    .SYNOPSIS
        Returns how a line of the tab Voorraad is shown: Below, NoCount or Normal.

    .DESCRIPTION
        A pure function for the colours of the tab Voorraad, with its own
        tests:

          NoCount  the product was never counted at this location: its stock
                   is unknown (CurrentStock empty, see Get-PSBarStock). Grey
          Below    the current stock is below MinStock (BelowMinimum).
                   Red
          Normal   everything else

        NoCount wins over Below: an unknown stock is never "below minimum".

    .PARAMETER Line
        A PSBar.Stock line of Get-PSBarStock.

    .EXAMPLE
        Get-PSBarStock | ForEach-Object { Get-PSBarStockRowStyle -Line $_ }
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [object]$Line
    )

    if ($null -eq $Line) { return 'NoCount' }
    $stock = $Line.CurrentStock
    if (($null -eq $stock) -or ($stock -is [DBNull]) -or ([string]$stock -eq '')) { return 'NoCount' }
    $below = $Line.BelowMinimum
    if (($below -is [bool]) -and $below) { return 'Below' }
    if (($below -is [string]) -and ($below -eq 'True')) { return 'Below' }
    'Normal'
}
