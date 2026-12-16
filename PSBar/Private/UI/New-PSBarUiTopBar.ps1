function New-PSBarUiTopBar {
    <#
    .SYNOPSIS
        Makes the white bar at the top of the dashboard with the title of the visible tab.

    .DESCRIPTION
        A white panel of 62 pixels high, docked at the top of the part right
        of the side bar, with a thin grey line at the bottom (drawn in the
        Paint event):

          TopBarTitle      the title of the visible tab, large and bold
          TopBarSubtitle   below it, in grey, where you are and what you
                           see, for example 'PSBAR-CAFE > de telling van
                           vandaag'

        The texts are filled by Update-PSBarUiNavigation, each time another
        tab becomes visible.

    .EXAMPLE
        $topBar = New-PSBarUiTopBar

    .EXAMPLE
        $topBar.Controls.Find('TopBarTitle', $true)[0].Text = 'Tellen'
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Only creates controls in memory; nothing outside the process changes.')]
    [CmdletBinding()]
    [OutputType([System.Object])]
    param ()

    $fontName = (Get-PSBarUiTheme).FontName

    $bar = New-Object -TypeName System.Windows.Forms.Panel
    $bar.Name      = 'TopBar'
    $bar.Dock      = [System.Windows.Forms.DockStyle]::Top
    $bar.Height    = 62
    $bar.BackColor = Get-PSBarUiColor -Name Surface
    $bar.Tag       = @{ Line = Get-PSBarUiColor -Name GridLine }
    $bar.Add_Paint({
            param ($source, $paintArgs)
            $pen = New-Object -TypeName System.Drawing.Pen -ArgumentList $source.Tag.Line
            try { $paintArgs.Graphics.DrawLine($pen, 0, $source.Height - 1, $source.Width, $source.Height - 1) }
            finally { $pen.Dispose() }
        })

    $title = New-Object -TypeName System.Windows.Forms.Label
    $title.Name      = 'TopBarTitle'
    $title.AutoSize  = $true
    $title.Font      = New-Object -TypeName System.Drawing.Font -ArgumentList $fontName, 16, ([System.Drawing.FontStyle]::Bold)
    $title.ForeColor = Get-PSBarUiColor -Name Text
    $title.Location  = New-Object -TypeName System.Drawing.Point -ArgumentList 20, 6

    $subtitle = New-Object -TypeName System.Windows.Forms.Label
    $subtitle.Name      = 'TopBarSubtitle'
    $subtitle.AutoSize  = $true
    $subtitle.Font      = New-Object -TypeName System.Drawing.Font -ArgumentList $fontName, 9
    $subtitle.ForeColor = Get-PSBarUiColor -Name MutedText
    $subtitle.Location  = New-Object -TypeName System.Drawing.Point -ArgumentList 22, 38

    $bar.Controls.Add($title)
    $bar.Controls.Add($subtitle)
    $bar
}
