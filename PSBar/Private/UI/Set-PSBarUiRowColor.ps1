function Set-PSBarUiRowColor {
    <#
    .SYNOPSIS
        Colours a row of a table, also when it is selected.

    .DESCRIPTION
        A selected row normally gets the selection colour of the table, so a
        red or orange row looks the same as any other once it is selected.
        This gives the row its colour, and as selection colour a darker
        shade of that same colour (80 % of every red, green and blue part):
        a selected red row stays red, just darker. The text stays dark
        (Text of Get-PSBarUiTheme).

    .PARAMETER Row
        The DataGridViewRow.

    .PARAMETER Color
        The colour: the name of a colour of Get-PSBarUiTheme (for example
        'Danger'), a System.Drawing.Color, or the name of a .NET colour (for
        example 'LightCoral').

    .EXAMPLE
        Set-PSBarUiRowColor -Row $grid.Rows[0] -Color Danger

    .EXAMPLE
        Set-PSBarUiRowColor -Row $grid.Rows[0] -Color ([System.Drawing.Color]::LightCoral)
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Only changes the colour of a row in the window; nothing outside the process changes.')]
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$Row,

        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$Color
    )

    $base = $Color
    if (-not ($base -is [System.Drawing.Color])) {
        if ((Get-PSBarUiTheme).Colors.Contains([string]$Color)) { $base = Get-PSBarUiColor -Name ([string]$Color) }
        else { $base = [System.Drawing.Color]::FromName([string]$Color) }
    }
    $darker = [System.Drawing.Color]::FromArgb([int]($base.R * 0.8), [int]($base.G * 0.8), [int]($base.B * 0.8))

    $Row.DefaultCellStyle.BackColor          = $base
    $Row.DefaultCellStyle.SelectionBackColor = $darker
    $Row.DefaultCellStyle.SelectionForeColor = Get-PSBarUiColor -Name Text
}
