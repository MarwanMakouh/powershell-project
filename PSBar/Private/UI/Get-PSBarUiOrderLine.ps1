function Get-PSBarUiOrderLine {
    <#
    .SYNOPSIS
        Returns the lines of the order proposal that the tab Bestellen shows now.

    .DESCRIPTION
        The lines in the state of the tab, filtered with Select-PSBarOrderLine
        on the supplier and location chosen in the two drop-down lists, and
        since version 1.5.0 on the text of the search field (Search in the
        state, Test-PSBarUiSearchMatch on the product). The table, the
        export and the mail all use this, so what is sent is what is
        visible.

    .PARAMETER State
        The hashtable of the tab Bestellen (see New-PSBarOrderTab).

    .EXAMPLE
        $lines = Get-PSBarUiOrderLine -State $page.Tag
    #>
    [CmdletBinding()]
    [OutputType([System.Object])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [hashtable]$State
    )

    $search = [string]$State['Search']
    Select-PSBarOrderLine -Line @($State.Lines) -Supplier ([string]$State.SupplierBox.SelectedItem) -Location ([string]$State.LocationBox.SelectedItem) |
        Where-Object { Test-PSBarUiSearchMatch -Text ([string]$_.Product) -Search $search }
}
