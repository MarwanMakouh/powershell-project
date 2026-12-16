function Import-PSBarCountGrid {
    <#
    .SYNOPSIS
        Fills the grid of the tab Tellen with the active products and their previous count.

    .DESCRIPTION
        Get-PSBarStock gives one line per active product with its category
        and the quantity of its last count (LastCountQuantity); that is the
        column Vorige telling, or '-' for a product that was never counted.
        The rows are sorted by category, then by product. Typed values that
        were not saved yet are lost: the grid is filled again.

        Since version 1.5.0 Get-PSBarStock runs in the background
        (Invoke-PSBarUiBackground), so the window can be drawn and moved
        while it reads. The first time the grid has no rows yet: a grey
        skeleton with a moving shine stands in for it, and the buttons are
        grey (Set-PSBarUiLoading). A later Vernieuwen keeps the rows in view.
        Show-PSBarCountGrid fills the grid with the lines.

        An error is shown with Show-PSBarUiError; the grid stays as it was.

    .PARAMETER Grid
        The grid of the tab Tellen.

    .PARAMETER Form
        The dashboard window.

    .EXAMPLE
        Import-PSBarCountGrid -Grid $grid -Form $form
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$Grid,

        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$Form
    )

    $loading = $null
    if (($Grid.Tag -is [hashtable]) -and ($Grid.Tag['Loading'] -is [hashtable])) { $loading = $Grid.Tag['Loading'] }
    if ($null -ne $loading) { Set-PSBarUiLoading -Target $loading -Loading $true -KeepData:($Grid.Rows.Count -gt 0) }
    Set-PSBarUiLastAction -Form $Form -Text 'Bezig met de producten ophalen...'

    Invoke-PSBarUiBackground -Context @{ Grid = $Grid; Form = $Form; Loading = $loading } -ScriptBlock {
        # A product that was never counted gives a warning; here it simply shows '-'.
        Get-PSBarStock -ErrorAction Stop -WarningAction SilentlyContinue
    } -OnComplete {
        param ($Result, $ErrorRecord, $Context)
        if ($null -ne $Context.Loading) { Set-PSBarUiLoading -Target $Context.Loading -Loading $false }
        if ($null -ne $ErrorRecord) {
            Show-PSBarUiError -ErrorRecord $ErrorRecord -Action 'De producten ophalen' -Form $Context.Form
            return
        }
        Show-PSBarCountGrid -Grid $Context.Grid -Form $Context.Form -Line @($Result | Where-Object { $null -ne $_ })
    }
}
