function Get-PSBarCountSummary {
    <#
    .SYNOPSIS
        Returns the figures of the summary bar of the tab Tellen.

    .DESCRIPTION
        A pure function, with its own tests. From the products that the tab
        shows and what the user typed so far:

          Products   the number of products in the table
          Filled     the cells with a valid count (ConvertFrom-PSBarCountGrid)
          Invalid    the cells with a wrong count: the red cells
          LastCount  the latest LastCountUtc of the products, in local time
                     (Get-PSBarUiLatestTime), or '-'

        Every value is text, ready for a label. Called again after every
        change of a cell, so Ingevuld and Fout follow the typing.

    .PARAMETER Line
        The stock lines of Get-PSBarStock that fill the table.

    .PARAMETER Row
        The rows of the table, as objects with ProductName and Text (the
        text of the column Nieuwe telling).

    .EXAMPLE
        Get-PSBarCountSummary -Line $lines -Row $rows

    .EXAMPLE
        (Get-PSBarCountSummary -Line @() -Row @()).Products

        Returns '0'.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]]$Line,

        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]]$Row
    )

    $converted = ConvertFrom-PSBarCountGrid -Row @($Row)
    [ordered]@{
        Products  = [string]@($Row).Count
        Filled    = [string]@($converted.Valid).Count
        Invalid   = [string]@($converted.Invalid).Count
        LastCount = Get-PSBarUiLatestTime -Value @($Line | ForEach-Object { $_.LastCountUtc })
    }
}
