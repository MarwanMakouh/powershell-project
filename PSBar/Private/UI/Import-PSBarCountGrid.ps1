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

    $Form.UseWaitCursor = $true
    try {
        # A product that was never counted gives a warning; here it simply shows '-'.
        $lines = @(Get-PSBarStock -ErrorAction Stop -WarningAction SilentlyContinue | Sort-Object -Property Category, Product)
    }
    catch {
        $Form.UseWaitCursor = $false
        Show-PSBarUiError -ErrorRecord $_ -Action 'De producten ophalen' -Form $Form
        return
    }

    $Grid.Rows.Clear()
    foreach ($line in $lines) {
        $previous = '-'
        if ($null -ne $line.LastCountQuantity) { $previous = [string]$line.LastCountQuantity }
        $index = $Grid.Rows.Add([string]$line.Product, [string]$line.Category, $previous, '')
        $Grid.Rows[$index].Tag = [string]$line.ProductId
    }
    if ($Grid.Tag -is [hashtable] -and $null -ne $Grid.Tag['SaveButton']) { $Grid.Tag['SaveButton'].Enabled = $true }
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
    $Form.UseWaitCursor = $false
    Set-PSBarUiLastAction -Form $Form -Text "$($lines.Count) product(en) geladen"
}
