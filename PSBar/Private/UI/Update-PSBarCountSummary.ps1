function Update-PSBarCountSummary {
    <#
    .SYNOPSIS
        Fills in the figures above the table of the tab Tellen from what the table holds now.

    .DESCRIPTION
        Reads every row of the table as ProductName and the text of
        Nieuwe telling, and gives them, with the stock lines that filled the
        table, to the pure function Get-PSBarCountSummary. The result goes
        to the summary bar with Set-PSBarUiSummary.

        Called after loading the table and after every check of a cell, so
        Ingevuld and Fout follow the typing. Without a summary bar in the
        Tag of the grid (an older or a test grid) it does nothing.

    .PARAMETER Grid
        The grid of the tab Tellen, with Summary and Lines in its Tag.

    .EXAMPLE
        Update-PSBarCountSummary -Grid $grid
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Only changes the text of labels in the window; nothing outside the process changes.')]
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$Grid
    )

    if (-not ($Grid.Tag -is [hashtable]) -or ($null -eq $Grid.Tag['Summary'])) { return }

    $rows = foreach ($row in $Grid.Rows) {
        # The cell being typed in is checked by its text, not yet its value.
        $text = [string]$row.Cells['NewCount'].Value
        if (($null -ne $Grid.CurrentCell) -and ($Grid.CurrentCell -eq $row.Cells['NewCount']) -and $Grid.IsCurrentCellInEditMode) {
            $text = [string]$Grid.EditingControl.Text
        }
        [PSCustomObject]@{ ProductName = [string]$row.Cells['Product'].Value; Text = $text }
    }
    $value = Get-PSBarCountSummary -Line @($Grid.Tag['Lines']) -Row @($rows)
    Set-PSBarUiSummary -Bar $Grid.Tag['Summary'] -Value $value
}
