function Get-PSBarUiColor {
    <#
    .SYNOPSIS
        Turns the name of a colour of the theme into a System.Drawing.Color.

    .DESCRIPTION
        Looks the name up in Get-PSBarUiTheme and turns its '#RRGGBB' into a
        colour that a control accepts. The hexadecimal text is read here,
        with [Convert]::ToInt32, so the function needs no WinForms and works
        on every platform. System.Drawing must be loaded (Import-PSBarUiAssembly).

        An unknown name is an error: a typing error in a colour name must
        not end as an invisible, black or transparent control.

    .PARAMETER Name
        The name of the colour, for example 'Accent' or 'Danger'.

    .EXAMPLE
        $button.BackColor = Get-PSBarUiColor -Name Accent

    .EXAMPLE
        Get-PSBarUiColor -Name Danger | Select-Object R, G, B

        Returns 254, 202, 202.
    #>
    [CmdletBinding()]
    [OutputType([System.Object])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Name
    )

    $colors = (Get-PSBarUiTheme).Colors
    if (-not $colors.Contains($Name)) {
        throw "The dashboard has no colour named '$Name'. Known colours: $(@($colors.Keys) -join ', ')."
    }
    $hex = ([string]$colors[$Name]).TrimStart('#')
    [System.Drawing.Color]::FromArgb(
        [Convert]::ToInt32($hex.Substring(0, 2), 16),
        [Convert]::ToInt32($hex.Substring(2, 2), 16),
        [Convert]::ToInt32($hex.Substring(4, 2), 16))
}
