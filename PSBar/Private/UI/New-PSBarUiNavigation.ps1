function New-PSBarUiNavigation {
    <#
    .SYNOPSIS
        Makes the column of buttons in the side bar that replaces the tabs of the TabControl.

    .DESCRIPTION
        The classic tabs of a TabControl cannot be given a modern look
        without drawing them yourself. So New-PSBarDashboardForm hides them,
        and this column of buttons in the side bar, one per tab page, takes
        their place:

          - a flat button per tab page, as wide as the side bar, with the
            title of the page and, in front of it, a small square with the
            first letter of that title (drawn in the Paint event)
          - a click shows that page (SelectedTab)
          - the button of the visible page is light indigo with dark indigo
            letters and an indigo square (Update-PSBarUiNavigation)

        The TabControl itself stays: it still holds the pages, and
        Ctrl+Tab still switches between them. Its SelectedIndexChanged event
        updates the buttons and the top bar, so they are right whichever way
        the page changed.

        Each button finds the TabControl, its page and the colours of its
        square through its Tag; the TabControl finds the column and the top
        bar through its own Tag.

    .PARAMETER TabControl
        The TabControl with the tab pages already added.

    .PARAMETER TopBar
        The top bar (New-PSBarUiTopBar) that shows the title of the visible
        page. Optional.

    .EXAMPLE
        $navigation = New-PSBarUiNavigation -TabControl $tabControl -TopBar $topBar
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Only creates controls in memory; nothing outside the process changes.')]
    [CmdletBinding()]
    [OutputType([System.Object])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$TabControl,

        [object]$TopBar
    )

    $fontName = (Get-PSBarUiTheme).FontName
    $font = New-Object -TypeName System.Drawing.Font -ArgumentList $fontName, 11

    $navigation = New-Object -TypeName System.Windows.Forms.FlowLayoutPanel
    $navigation.Name          = 'Navigation'
    $navigation.Dock          = [System.Windows.Forms.DockStyle]::Fill
    $navigation.FlowDirection = [System.Windows.Forms.FlowDirection]::TopDown
    $navigation.WrapContents  = $false
    $navigation.Padding       = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 8, 2, 8, 2
    $navigation.BackColor     = Get-PSBarUiColor -Name Surface

    foreach ($page in $TabControl.TabPages) {
        $button = New-Object -TypeName System.Windows.Forms.Button
        $button.Name      = "Nav$($page.Name)"
        $button.Text      = $page.Text
        $button.Font      = $font
        $button.Size      = New-Object -TypeName System.Drawing.Size -ArgumentList 182, 40
        $button.Margin    = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 0, 0, 0, 4
        # Room on the left for the square with the first letter.
        $button.Padding   = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 40, 0, 0, 0
        $button.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
        $button.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
        $button.FlatAppearance.BorderSize = 0
        $button.Cursor    = [System.Windows.Forms.Cursors]::Hand
        $button.UseVisualStyleBackColor = $false
        $button.Tag = @{
            TabControl = $TabControl
            Page       = $page
            Letter     = $page.Text.Substring(0, 1).ToUpperInvariant()
            SquareBack = Get-PSBarUiColor -Name Initial
            SquareFore = Get-PSBarUiColor -Name InitialText
            LetterFont = New-Object -TypeName System.Drawing.Font -ArgumentList $fontName, 9, ([System.Drawing.FontStyle]::Bold)
        }
        $button.Add_Click({
                param ($source)
                $source.Tag.TabControl.SelectedTab = $source.Tag.Page
                Update-PSBarUiNavigation -TabControl $source.Tag.TabControl
            })
        # The square with the first letter, drawn over the flat button.
        $button.Add_Paint({
                param ($source, $paintArgs)
                $tag = $source.Tag
                $square = New-Object -TypeName System.Drawing.Rectangle -ArgumentList 10, ([int](($source.Height - 24) / 2)), 24, 24
                $back = New-Object -TypeName System.Drawing.SolidBrush -ArgumentList $tag.SquareBack
                $fore = New-Object -TypeName System.Drawing.SolidBrush -ArgumentList $tag.SquareFore
                $format = New-Object -TypeName System.Drawing.StringFormat
                try {
                    $format.Alignment     = [System.Drawing.StringAlignment]::Center
                    $format.LineAlignment = [System.Drawing.StringAlignment]::Center
                    $paintArgs.Graphics.FillRectangle($back, $square)
                    $paintArgs.Graphics.DrawString($tag.Letter, $tag.LetterFont, $fore, [System.Drawing.RectangleF]$square, $format)
                }
                finally {
                    $back.Dispose()
                    $fore.Dispose()
                    $format.Dispose()
                }
            })
        $navigation.Controls.Add($button)
    }

    $TabControl.Tag = @{ Navigation = $navigation; TopBar = $TopBar }
    if (($null -ne $TopBar) -and ($TopBar.Tag -is [hashtable])) { $TopBar.Tag['TabControl'] = $TabControl }
    $TabControl.Add_SelectedIndexChanged({
            param ($source)
            Update-PSBarUiNavigation -TabControl $source
        })
    Update-PSBarUiNavigation -TabControl $TabControl
    $navigation
}
