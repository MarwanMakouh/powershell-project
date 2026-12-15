function Set-PSBarUiGridStyle {
    <#
    .SYNOPSIS
        Gives a table of the dashboard its look: readable headers, calm rows, no hidden colours.

    .DESCRIPTION
        One look for every DataGridView of the dashboard, so the tabs look
        alike. Every colour comes from Get-PSBarUiTheme:

          - headers in bold, dark grey letters on a very light grey
            (TableHeader), without lines between them, with their own style
            (EnableHeadersVisualStyles off, or Windows ignores it); a long
            header wraps to a second line and the header row grows with it
            (AutoSize), so no header is cut off
          - a white background (Surface), also below the last row, no frame
            around the table, thin light lines between the rows only, and
            every second row very light grey
          - some space inside every cell, and rows of -RowHeight
          - no row header column, no adding or removing rows, no sorting by
            clicking a header: the rows are text, so 10 would come before 9
          - a selection that does not hide the colour of a row: light blue
            (Selection) for a normal row; a coloured row gets its own,
            darker shade from Set-PSBarUiRowColor

        The columns themselves come from Add-PSBarUiGridColumn.

    .PARAMETER Grid
        The DataGridView.

    .PARAMETER FontSize
        The size of the letters, in points. Default: 12.

    .PARAMETER RowHeight
        The height of a row, in pixels. Default: 34.

    .EXAMPLE
        Set-PSBarUiGridStyle -Grid $grid -FontSize 14 -RowHeight 42
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Only changes the look of a control in the window; nothing outside the process changes.')]
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$Grid,

        [ValidateRange(8, 28)]
        [int]$FontSize = 12,

        [ValidateRange(20, 80)]
        [int]$RowHeight = 34
    )

    $fontName = (Get-PSBarUiTheme).FontName
    $font     = New-Object -TypeName System.Drawing.Font -ArgumentList $fontName, $FontSize
    $boldFont = New-Object -TypeName System.Drawing.Font -ArgumentList $fontName, $FontSize, ([System.Drawing.FontStyle]::Bold)
    $padding  = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 6, 2, 6, 2

    $Grid.Font                  = $font
    $Grid.BackgroundColor       = Get-PSBarUiColor -Name Surface
    $Grid.BorderStyle           = [System.Windows.Forms.BorderStyle]::None
    $Grid.CellBorderStyle       = [System.Windows.Forms.DataGridViewCellBorderStyle]::SingleHorizontal
    $Grid.GridColor             = Get-PSBarUiColor -Name GridLine
    $Grid.RowHeadersVisible     = $false
    $Grid.AllowUserToAddRows    = $false
    $Grid.AllowUserToDeleteRows = $false
    $Grid.AllowUserToResizeRows = $false
    $Grid.AutoSizeColumnsMode   = [System.Windows.Forms.DataGridViewAutoSizeColumnsMode]::Fill
    $Grid.RowTemplate.Height    = $RowHeight

    # Headers: own style, bold, wrapping, and a header row that grows with them.
    $Grid.EnableHeadersVisualStyles   = $false
    $Grid.ColumnHeadersBorderStyle    = [System.Windows.Forms.DataGridViewHeaderBorderStyle]::None
    $Grid.ColumnHeadersHeightSizeMode = [System.Windows.Forms.DataGridViewColumnHeadersHeightSizeMode]::AutoSize
    $header = $Grid.ColumnHeadersDefaultCellStyle
    $header.Font               = $boldFont
    $header.BackColor          = Get-PSBarUiColor -Name TableHeader
    $header.ForeColor          = Get-PSBarUiColor -Name TableHeaderText
    $header.SelectionBackColor = $header.BackColor
    $header.SelectionForeColor = $header.ForeColor
    $header.WrapMode           = [System.Windows.Forms.DataGridViewTriState]::True
    $header.Padding            = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 6, 8, 6, 8
    $header.Alignment          = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleLeft

    # Rows: some room, a calm selection, every second row very light grey.
    $cells = $Grid.DefaultCellStyle
    $cells.Padding            = $padding
    $cells.BackColor          = Get-PSBarUiColor -Name Surface
    $cells.ForeColor          = Get-PSBarUiColor -Name Text
    $cells.SelectionBackColor = Get-PSBarUiColor -Name Selection
    $cells.SelectionForeColor = Get-PSBarUiColor -Name Text
    $Grid.AlternatingRowsDefaultCellStyle.BackColor = Get-PSBarUiColor -Name TableHeader
}
