function Show-PSBarCountFilter {
    <#
    .SYNOPSIS
        Shows only the products of the chosen category in the table of the tab Tellen.

    .DESCRIPTION
        Hides every row whose Categorie differs from the category chosen in
        the filter buttons (CategoryFilter in the Tag of the grid); with
        Alle every row is visible again. The rows are only hidden, not
        removed: a count typed in a hidden row stays, and Opslaan still
        saves it, and the figures above the table still count it.

        The current cell is released first (a hidden row cannot hold it),
        and afterwards the first visible cell of Nieuwe telling becomes the
        current cell, ready to type.

    .PARAMETER Grid
        The grid of the tab Tellen, with CategoryFilter in its Tag.

    .EXAMPLE
        Show-PSBarCountFilter -Grid $grid
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Only changes what the window shows; nothing outside the process changes.')]
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$Grid
    )

    $category = 'Alle'
    if (($Grid.Tag -is [hashtable]) -and ($null -ne $Grid.Tag['CategoryFilter'])) {
        $category = [string]$Grid.Tag['CategoryFilter'].Tag['Selected']
    }

    $null = $Grid.EndEdit()
    $Grid.CurrentCell = $null
    $firstVisible = $null
    foreach ($row in $Grid.Rows) {
        $row.Visible = ($category -eq 'Alle') -or ([string]$row.Cells['Category'].Value -ieq $category)
        if ($row.Visible -and ($null -eq $firstVisible)) { $firstVisible = $row }
    }
    $Grid.ClearSelection()
    if ($null -ne $firstVisible) { $Grid.CurrentCell = $firstVisible.Cells['NewCount'] }
}
