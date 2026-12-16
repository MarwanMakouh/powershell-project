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

          TopBarSearch     on the right, a search field (version 1.5.0)
                           with the grey hint 'Zoek een product...' while
                           it is empty; typing filters the visible tab
                           (Invoke-PSBarUiSearch). Hidden on a tab that
                           cannot be searched

        The texts are filled by Update-PSBarUiNavigation, each time another
        tab becomes visible. The Tag holds the TabControl, set by
        New-PSBarUiNavigation, and Filling, which is $true while the field
        is filled by code, so that does not count as typing.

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
    $bar.Tag       = @{ Line = Get-PSBarUiColor -Name GridLine; TabControl = $null; Filling = $false }
    # Wide at the start, so the search field anchored on the right keeps its
    # place when the bar is docked and gets its real width.
    $bar.Width     = 1000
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

    # --- The search field ------------------------------------------------------------------------
    $search = New-Object -TypeName System.Windows.Forms.TextBox
    $search.Name        = 'TopBarSearch'
    $search.Font        = New-Object -TypeName System.Drawing.Font -ArgumentList $fontName, 11
    $search.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
    $search.Width       = 260
    $search.Location    = New-Object -TypeName System.Drawing.Point -ArgumentList ($bar.Width - 20 - 260), 17
    $search.Anchor      = [System.Windows.Forms.AnchorStyles]'Top, Right'
    $search.ForeColor   = Get-PSBarUiColor -Name Text
    # A grey hint inside the empty field; WinForms of .NET Framework has no
    # placeholder text, so a label lies over the field while it is empty.
    $hint = New-Object -TypeName System.Windows.Forms.Label
    $hint.Name      = 'TopBarSearchHint'
    $hint.Text      = 'Zoek een product...'
    $hint.AutoSize  = $true
    $hint.Font      = $search.Font
    $hint.ForeColor = Get-PSBarUiColor -Name MutedText
    $hint.BackColor = Get-PSBarUiColor -Name Surface
    $hint.Location  = New-Object -TypeName System.Drawing.Point -ArgumentList 2, 1
    $hint.Cursor    = [System.Windows.Forms.Cursors]::IBeam
    $hint.Add_Click({ param ($source) $null = $source.Parent.Focus() })
    $search.Controls.Add($hint)
    $search.Add_TextChanged({
            param ($source)
            $source.Controls['TopBarSearchHint'].Visible = ($source.Text -eq '')
            $topBar = $source.Parent
            if ($topBar.Tag['Filling'] -or ($null -eq $topBar.Tag['TabControl'])) { return }
            Invoke-PSBarUiSearch -TabControl $topBar.Tag['TabControl'] -Text $source.Text
        })

    $bar.Controls.Add($title)
    $bar.Controls.Add($subtitle)
    $bar.Controls.Add($search)
    $bar
}
