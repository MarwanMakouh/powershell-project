function Set-PSBarCountCellState {
    <#
    .SYNOPSIS
        Marks a cell of the column Nieuwe telling as valid or wrong, and enables Opslaan accordingly.

    .DESCRIPTION
        Checks the text with ConvertFrom-PSBarCountGrid, the same rules as
        when saving:

          - wrong: the cell gets a red background, the reason as tooltip,
            and the Tag 'Invalid'
          - valid or empty: the normal colour, no tooltip, no Tag

        Then the button Opslaan (in the Tag of the grid) is enabled only
        when no cell of the column is marked 'Invalid'.

        Returns $true when the text is valid or empty, $false when it is
        wrong.

    .PARAMETER Grid
        The grid of the tab Tellen.

    .PARAMETER Cell
        The cell to check.

    .PARAMETER Text
        The text to check: the text being typed, or the value of the cell.

    .EXAMPLE
        Set-PSBarCountCellState -Grid $grid -Cell $grid.CurrentCell -Text '2,5'

        Colours the cell red with the tooltip 'Alleen hele aantallen: geen komma of punt.'
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Only changes the colour and tooltip of a cell in the window; nothing outside the process changes.')]
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$Grid,

        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$Cell,

        [AllowEmptyString()]
        [AllowNull()]
        [string]$Text
    )

    if ($Cell.OwningColumn.Name -ne 'NewCount') { return $true }

    $check = ConvertFrom-PSBarCountGrid -Row @([PSCustomObject]@{ ProductName = ''; Text = $Text })
    $isValid = (@($check.Invalid).Count -eq 0)
    if ($isValid) {
        $Cell.Tag = $null
        $Cell.ToolTipText = ''
        $Cell.Style.BackColor = [System.Drawing.Color]::Empty
    }
    else {
        $Cell.Tag = 'Invalid'
        $Cell.ToolTipText = $check.Invalid[0].Reason
        $Cell.Style.BackColor = Get-PSBarUiColor -Name Danger
    }

    $anyInvalid = $false
    foreach ($row in $Grid.Rows) {
        if ($row.Cells['NewCount'].Tag -eq 'Invalid') { $anyInvalid = $true; break }
    }
    if (($Grid.Tag -is [hashtable]) -and ($null -ne $Grid.Tag['SaveButton'])) {
        $Grid.Tag['SaveButton'].Enabled = -not $anyInvalid
    }
    # Ingevuld and Fout above the table follow the typing.
    Update-PSBarCountSummary -Grid $Grid
    $isValid
}
