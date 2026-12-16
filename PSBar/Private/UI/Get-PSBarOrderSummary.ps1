function Get-PSBarOrderSummary {
    <#
    .SYNOPSIS
        Returns the figures of the summary bar of the tab Bestellen.

    .DESCRIPTION
        A pure function, with its own tests. From all lines of the order
        proposal that were read:

          Lines         the number of lines
          Suppliers     the number of different suppliers
          Quantity      the sum of OrderQuantity, with a dot every thousand
                        (1.126), as Belgians write it
          WithActivity  the lines with a planned activity (PlannedActivities
                        not empty; 0 when the proposal has no such column)

        Every value is text, ready for a label.

    .PARAMETER Line
        The lines of Get-PSBarOrderProposal.

    .EXAMPLE
        Get-PSBarOrderSummary -Line $lines

    .EXAMPLE
        (Get-PSBarOrderSummary -Line @()).Quantity

        Returns '0'.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]]$Line
    )

    $quantity = 0
    $withActivity = 0
    foreach ($item in @($Line)) {
        $number = 0
        if ([int]::TryParse([string]$item.OrderQuantity, [ref]$number)) { $quantity += $number }
        $activity = $item.PSObject.Properties['PlannedActivities']
        if (($null -ne $activity) -and -not [string]::IsNullOrWhiteSpace([string]$activity.Value)) { $withActivity++ }
    }
    $suppliers = @($Line | ForEach-Object { [string]$_.Supplier } | Where-Object { $_ -ne '' } | Sort-Object -Unique)

    [ordered]@{
        Lines        = [string]@($Line).Count
        Suppliers    = [string]$suppliers.Count
        Quantity     = $quantity.ToString('N0', [Globalization.CultureInfo]::GetCultureInfo('nl-BE'))
        WithActivity = [string]$withActivity
    }
}
