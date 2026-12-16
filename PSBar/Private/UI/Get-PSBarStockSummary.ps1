function Get-PSBarStockSummary {
    <#
    .SYNOPSIS
        Returns the figures of the summary bar of the tab Voorraad.

    .DESCRIPTION
        A pure function, with its own tests. From all stock lines that were
        read, not only the ones the filters show, so the figures do not
        jump when a filter changes:

          Products   the number of different products
          Below      the lines below the minimum (Get-PSBarStockRowStyle)
          NoCount    the lines that were never counted
          Fourth     on the central host the number of locations
                     (Locations), on a bar location the latest count in
                     local time (LastCount)

        Every value is text, ready for a label.

    .PARAMETER Line
        The stock lines of Get-PSBarStock.

    .PARAMETER IsCentral
        The tab runs on the central host: the fourth figure is the number of
        locations instead of the latest count.

    .EXAMPLE
        Get-PSBarStockSummary -Line $lines

    .EXAMPLE
        (Get-PSBarStockSummary -Line $lines -IsCentral).Locations
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]]$Line,

        [switch]$IsCentral
    )

    $below = 0
    $noCount = 0
    foreach ($item in @($Line)) {
        $style = Get-PSBarStockRowStyle -Line $item
        if ($style -eq 'Below') { $below++ }
        elseif ($style -eq 'NoCount') { $noCount++ }
    }
    $products = @($Line | ForEach-Object { [string]$_.Product } | Where-Object { $_ -ne '' } | Sort-Object -Unique)

    $summary = [ordered]@{
        Products = [string]$products.Count
        Below    = [string]$below
        NoCount  = [string]$noCount
    }
    if ($IsCentral) {
        $locations = @($Line | ForEach-Object { [string]$_.Location } | Where-Object { $_ -ne '' } | Sort-Object -Unique)
        $summary['Locations'] = [string]$locations.Count
    }
    else {
        $summary['LastCount'] = Get-PSBarUiLatestTime -Value @($Line | ForEach-Object { $_.LastCountUtc })
    }
    $summary
}
