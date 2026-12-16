function Show-PSBarCountGrid {
    <#
    .SYNOPSIS
        Fills the grid of the tab Tellen with the active products and their previous count.

    .DESCRIPTION
        Get-PSBarStock gives one line per active product with its category
        and the quantity of its last count (LastCountQuantity); that is the
        column Vorige telling, or '-' for a product that was never counted.
        The rows are sorted by category, then by product. Typed values that
        were not saved yet are lost: the grid is filled again.

        Then the filter buttons get the categories, the figures above the
        grid are counted again, and the first visible cell of Nieuwe
        telling becomes the current cell, ready to type.

        Reads nothing itself: Import-PSBarCountGrid reads the lines in the
        background and calls this when they are there.

    .PARAMETER Grid
        The grid of the tab Tellen.

    .PARAMETER Form
        The dashboard window, for the status bar.

    .PARAMETER Line
        The lines of Get-PSBarStock.

    .EXAMPLE
        Show-PSBarCountGrid -Grid $grid -Form $form -Line (Get-PSBarStock)
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Only changes what the window shows; nothing outside the process changes.')]
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$Grid,

        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$Form,

        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]]$Line
    )

    $lines = @($Line | Sort-Object -Property Category, Product)
    $Grid.Rows.Clear()
    foreach ($item in $lines) {
        $previous = '-'
        if ($null -ne $item.LastCountQuantity) { $previous = [string]$item.LastCountQuantity }
        $index = $Grid.Rows.Add([string]$item.Product, [string]$item.Category, $previous, '')
        $Grid.Rows[$index].Tag = [string]$item.ProductId
    }
    if (($Grid.Tag -is [hashtable]) -and ($null -ne $Grid.Tag['SaveButton'])) { $Grid.Tag['SaveButton'].Enabled = $true }
    if ($Grid.Tag -is [hashtable]) {
        $Grid.Tag['Lines'] = $lines
        if ($null -ne $Grid.Tag['CategoryFilter']) {
            Set-PSBarUiSegmentOption -Segment $Grid.Tag['CategoryFilter'] -Option @(Get-PSBarUiFilterOption -Value @($lines | ForEach-Object { [string]$_.Category }))
            Show-PSBarCountFilter -Grid $Grid
        }
        Update-PSBarCountSummary -Grid $Grid
    }
    # Ready to type: the first visible cell of Nieuwe telling, nothing else selected.
    $Grid.ClearSelection()
    $firstVisible = @($Grid.Rows | Where-Object { $_.Visible }) | Select-Object -First 1
    if ($null -ne $firstVisible) { $Grid.CurrentCell = $firstVisible.Cells['NewCount'] }
    Set-PSBarUiLastAction -Form $Form -Text "$($lines.Count) product(en) geladen"
}
