function Get-PSBarUiOrderLine {
    <#
    .SYNOPSIS
        Returns the lines of the order proposal that the tab Bestellen shows now.

    .DESCRIPTION
        The lines in the state of the tab, filtered with Select-PSBarOrderLine
        on the supplier and location chosen in the two drop-down lists. The
        table, the export and the mail all use this, so what is sent is what
        is visible.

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

    Select-PSBarOrderLine -Line @($State.Lines) -Supplier ([string]$State.SupplierBox.SelectedItem) -Location ([string]$State.LocationBox.SelectedItem)
}
