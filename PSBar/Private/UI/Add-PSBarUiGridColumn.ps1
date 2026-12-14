function Add-PSBarUiGridColumn {
    <#
    .SYNOPSIS
        Adds a text column to a table of the dashboard.

    .DESCRIPTION
        Every table of the dashboard fills its width (AutoSizeColumnsMode
        Fill). -Weight says how much of that width a column gets compared
        to the others: a product name gets more room than a number. A column
        never gets narrower than -MinimumWidth, so its header and its values
        stay readable when the window is small; then a scroll bar appears.

        A number (-Numeric) is aligned to the right, its header too, so the
        digits line up. Clicking a header does not sort (NotSortable): the
        values are text, and sorting text puts 10 before 9.

        Returns nothing; the column is added to the grid.

    .PARAMETER Grid
        The DataGridView.

    .PARAMETER Name
        The name of the column, to find its cells: $row.Cells['Name'].

    .PARAMETER Header
        The text in the header.

    .PARAMETER Weight
        The share of the width, compared to the other columns. Default: 10.

    .PARAMETER MinimumWidth
        The smallest width in pixels. Default: 70.

    .PARAMETER Numeric
        Align the column to the right.

    .PARAMETER ReadOnly
        The user cannot change the cells of this column.

    .EXAMPLE
        Add-PSBarUiGridColumn -Grid $grid -Name CurrentStock -Header Voorraad -Weight 8 -Numeric -ReadOnly
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$Grid,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Header,

        [ValidateRange(1, 100)]
        [int]$Weight = 10,

        [ValidateRange(20, 1000)]
        [int]$MinimumWidth = 70,

        [switch]$Numeric,

        [switch]$ReadOnly
    )

    $column = New-Object -TypeName System.Windows.Forms.DataGridViewTextBoxColumn
    $column.Name         = $Name
    $column.HeaderText   = $Header
    $column.FillWeight   = $Weight
    $column.MinimumWidth = $MinimumWidth
    $column.ReadOnly     = [bool]$ReadOnly
    $column.SortMode     = [System.Windows.Forms.DataGridViewColumnSortMode]::NotSortable
    if ($Numeric) {
        $column.DefaultCellStyle.Alignment = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleRight
        $column.HeaderCell.Style.Alignment = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleRight
    }
    $null = $Grid.Columns.Add($column)
}
