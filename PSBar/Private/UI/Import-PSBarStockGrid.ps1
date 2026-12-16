function Import-PSBarStockGrid {
    <#
    .SYNOPSIS
        Reads the stock for the tab Voorraad and shows it.

    .DESCRIPTION
        Calls Get-PSBarStock (on the central host for every location), keeps
        the lines in the state of the tab, fills the list Locatie with the
        locations that were found, and shows the table with
        Show-PSBarStockGrid. The warning of Get-PSBarStock about products
        that were never counted is not shown: those lines are grey in the
        table. An error is shown with Show-PSBarUiError.

    .PARAMETER State
        The hashtable of the tab Voorraad (see New-PSBarStockTab).

    .EXAMPLE
        Import-PSBarStockGrid -State $page.Tag
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [hashtable]$State
    )

    $State.Form.UseWaitCursor = $true
    try {
        $State.Lines = @(Get-PSBarStock -ErrorAction Stop -WarningAction SilentlyContinue | Sort-Object -Property Location, Category, Product)
    }
    catch {
        $State.Form.UseWaitCursor = $false
        Show-PSBarUiError -ErrorRecord $_ -Action 'De voorraad ophalen' -Form $State.Form
        return
    }
    $State.Form.UseWaitCursor = $false

    if ($null -ne $State['LocationFilter']) {
        Set-PSBarUiSegmentOption -Segment $State.LocationFilter -Option @(Get-PSBarUiFilterOption -Value @($State.Lines | ForEach-Object { [string]$_.Location }))
    }
    Show-PSBarStockGrid -State $State
    Set-PSBarUiLastAction -Form $State.Form -Text 'Voorraad vernieuwd'
}
