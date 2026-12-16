function New-PSBarUiSummaryBar {
    <#
    .SYNOPSIS
        Makes the bar with the key figures at the top of a tab of the dashboard.

    .DESCRIPTION
        A white bar with a thin grey frame, split in equal parts, one per
        figure (drawn in the Paint event, in the colours of
        Get-PSBarUiTheme). Each part shows:

          - a small coloured dot and a grey caption, for example
            'Onder minimum'
          - below it the figure in large bold letters, in a label named
            Summary<Name>, for example SummaryBelow. It starts as '-'

        Set-PSBarUiSummary fills in the figures once the data is there.

        The bar sits in a panel of 88 pixels high, docked at the top, with
        12 pixels of room below it.

    .PARAMETER Item
        The figures, in order: hashtables with Name (used in the label
        name), Label (the caption) and Dot (DotBlue, DotGreen, DotAmber,
        DotRed or DotGrey).

    .EXAMPLE
        $summary = New-PSBarUiSummaryBar -Item @(
            @{ Name = 'Hosts'; Label = 'Hosts'; Dot = 'DotBlue' }
            @{ Name = 'Healthy'; Label = 'Healthy'; Dot = 'DotGreen' }
        )
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Only creates controls in memory; nothing outside the process changes.')]
    [CmdletBinding()]
    [OutputType([System.Object])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [hashtable[]]$Item
    )

    $fontName = (Get-PSBarUiTheme).FontName
    $captionFont = New-Object -TypeName System.Drawing.Font -ArgumentList $fontName, 9
    $valueFont   = New-Object -TypeName System.Drawing.Font -ArgumentList $fontName, 17, ([System.Drawing.FontStyle]::Bold)
    $border = Get-PSBarUiColor -Name Border
    $line   = Get-PSBarUiColor -Name GridLine

    $area = New-Object -TypeName System.Windows.Forms.Panel
    $area.Name    = 'SummaryArea'
    $area.Dock    = [System.Windows.Forms.DockStyle]::Top
    $area.Height  = 88
    $area.Padding = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 0, 0, 0, 12

    $bar = New-Object -TypeName System.Windows.Forms.TableLayoutPanel
    $bar.Name        = 'SummaryBar'
    $bar.Dock        = [System.Windows.Forms.DockStyle]::Fill
    $bar.BackColor   = Get-PSBarUiColor -Name Surface
    $bar.ColumnCount = $Item.Count
    $bar.RowCount    = 1
    $bar.Padding     = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 1
    $bar.Tag         = @{ Border = $border; Line = $line }
    foreach ($index in 0..($Item.Count - 1)) {
        $null = $bar.ColumnStyles.Add((New-Object -TypeName System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent), (100 / $Item.Count)))
    }
    $null = $bar.RowStyles.Add((New-Object -TypeName System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent), 100))
    # The frame around the bar, and a line between two figures.
    $bar.Add_Paint({
            param ($source, $paintArgs)
            $framePen = New-Object -TypeName System.Drawing.Pen -ArgumentList $source.Tag.Border
            $linePen  = New-Object -TypeName System.Drawing.Pen -ArgumentList $source.Tag.Line
            try {
                $paintArgs.Graphics.DrawRectangle($framePen, 0, 0, $source.Width - 1, $source.Height - 1)
                $widths = $source.GetColumnWidths()
                $x = 1
                for ($column = 0; $column -lt ($widths.Count - 1); $column++) {
                    $x += $widths[$column]
                    $paintArgs.Graphics.DrawLine($linePen, $x, 10, $x, $source.Height - 10)
                }
            }
            finally {
                $framePen.Dispose()
                $linePen.Dispose()
            }
        })

    $column = 0
    foreach ($figure in $Item) {
        $cell = New-Object -TypeName System.Windows.Forms.Panel
        $cell.Name   = "SummaryCell$($figure.Name)"
        $cell.Dock   = [System.Windows.Forms.DockStyle]::Fill
        $cell.Margin = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 0

        # The dot is drawn, not typed: a bullet character could be missing
        # from the fonts of Windows Server Core.
        $dot = New-Object -TypeName System.Windows.Forms.Panel
        $dot.Name     = "SummaryDot$($figure.Name)"
        $dot.Size     = New-Object -TypeName System.Drawing.Size -ArgumentList 9, 9
        $dot.Location = New-Object -TypeName System.Drawing.Point -ArgumentList 15, 14
        $dot.Tag      = Get-PSBarUiColor -Name ([string]$figure.Dot)
        $dot.Add_Paint({
                param ($source, $paintArgs)
                $paintArgs.Graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
                $brush = New-Object -TypeName System.Drawing.SolidBrush -ArgumentList $source.Tag
                try { $paintArgs.Graphics.FillEllipse($brush, 0, 0, $source.Width - 1, $source.Height - 1) }
                finally { $brush.Dispose() }
            })

        $caption = New-Object -TypeName System.Windows.Forms.Label
        $caption.Name      = "SummaryLabel$($figure.Name)"
        $caption.Text      = [string]$figure.Label
        $caption.AutoSize  = $true
        $caption.Font      = $captionFont
        $caption.ForeColor = Get-PSBarUiColor -Name MutedText
        $caption.Location  = New-Object -TypeName System.Drawing.Point -ArgumentList 28, 10

        $value = New-Object -TypeName System.Windows.Forms.Label
        $value.Name      = "Summary$($figure.Name)"
        $value.Text      = '-'
        $value.AutoSize  = $true
        $value.Font      = $valueFont
        $value.ForeColor = Get-PSBarUiColor -Name Text
        $value.Location  = New-Object -TypeName System.Drawing.Point -ArgumentList 12, 30

        # While loading: a small grey bar in the place of the figure
        # (Set-PSBarUiLoading), with the same shine as the skeleton.
        $placeholder = New-Object -TypeName System.Windows.Forms.Panel
        $placeholder.Name     = "SummarySkeleton$($figure.Name)"
        $placeholder.Size     = New-Object -TypeName System.Drawing.Size -ArgumentList 64, 24
        $placeholder.Location = New-Object -TypeName System.Drawing.Point -ArgumentList 14, 34
        $placeholder.Visible  = $false
        $placeholder.Tag      = @{ Shimmer = @{ Phase = -200 }; Base = Get-PSBarUiColor -Name SkeletonBase; Shine = Get-PSBarUiColor -Name SkeletonShine }
        $placeholder.Add_Paint({
                param ($source, $paintArgs)
                $tag = $source.Tag
                $bounds = [System.Drawing.Rectangle]::new(0, 0, $source.Width, $source.Height)
                Write-PSBarUiShimmer -Graphics $paintArgs.Graphics -Bounds $bounds -Phase ([int]$tag.Shimmer.Phase / 4) -Base $tag.Base -Shine $tag.Shine
            })

        $cell.Controls.AddRange([System.Windows.Forms.Control[]]@($dot, $caption, $value, $placeholder))
        $bar.Controls.Add($cell, $column, 0)
        $column++
    }

    $area.Controls.Add($bar)
    $area
}
