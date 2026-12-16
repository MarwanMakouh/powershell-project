function New-PSBarUiSkeleton {
    <#
    .SYNOPSIS
        Makes the grey placeholder that stands in for a table or a list of cards while the data loads.

    .DESCRIPTION
        Skeleton loading: instead of an empty table and a wait cursor, the
        place of the data shows grey bars in the shape of what is coming,
        with a light shine that glides over them. The window looks ready at
        once, and the user sees where the data will appear.

        A panel, docked Fill like the table or the list it stands in for,
        and hidden until Set-PSBarUiLoading shows it. Its Paint event draws
        with Write-PSBarUiShimmer:

          Table   a header and rows of bars, as wide as the columns of a
                  table
          Cards   three white cards with a frame and bars, as the host list
                  of the tab Status

        The widths of the bars differ per row, but always the same way, so
        the picture does not jump while it is drawn again. The Tag holds
        the kind, the colours and the Phase of the shine (a hashtable that
        Set-PSBarUiLoading shares with the small bars in the summary bar).

    .PARAMETER Name
        The name of the panel, for example 'CountSkeleton'.

    .PARAMETER Kind
        Table or Cards.

    .EXAMPLE
        $skeleton = New-PSBarUiSkeleton -Name 'CountSkeleton' -Kind Table
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Only creates a control in memory; nothing outside the process changes.')]
    [CmdletBinding()]
    [OutputType([System.Object])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [ValidateSet('Table', 'Cards')]
        [string]$Kind
    )

    $panel = New-Object -TypeName System.Windows.Forms.Panel
    $panel.Name    = $Name
    $panel.Dock    = [System.Windows.Forms.DockStyle]::Fill
    $panel.Visible = $false
    if ($Kind -eq 'Table') { $panel.BackColor = Get-PSBarUiColor -Name Surface }
    else { $panel.BackColor = Get-PSBarUiColor -Name Background }
    # Draw without flicker: the shine redraws the panel many times a second.
    $doubleBuffered = [System.Windows.Forms.Control].GetProperty('DoubleBuffered', [System.Reflection.BindingFlags]'Instance, NonPublic')
    $doubleBuffered.SetValue($panel, $true, $null)
    $panel.Tag = @{
        Kind    = $Kind
        Shimmer = @{ Phase = -200 }
        Base    = Get-PSBarUiColor -Name SkeletonBase
        Shine   = Get-PSBarUiColor -Name SkeletonShine
        Card    = Get-PSBarUiColor -Name Surface
        Border  = Get-PSBarUiColor -Name Border
    }
    $panel.Add_Paint({
            param ($source, $paintArgs)
            $tag = $source.Tag
            $graphics = $paintArgs.Graphics
            $phase = [int]$tag.Shimmer.Phase
            $width = $source.ClientSize.Width
            # Fixed widths per row (in % of a column), so the picture stays the same.
            $pattern = @(62, 45, 70, 52, 38, 66, 48, 57)

            if ($tag.Kind -eq 'Table') {
                $columns = @(0.02, 0.44, 0.68, 0.86)
                $span    = @(0.38, 0.20, 0.14, 0.12)
                foreach ($column in 0..3) {
                    $bar = [System.Drawing.Rectangle]::new(([int]($width * $columns[$column])), 14, ([int]($width * $span[$column] * 0.55)), 12)
                    Write-PSBarUiShimmer -Graphics $graphics -Bounds $bar -Phase $phase -Base $tag.Base -Shine $tag.Shine
                }
                $row = 0
                for ($y = 56; $y -lt ($source.ClientSize.Height - 20); $y += 42) {
                    foreach ($column in 0..3) {
                        $percent = $pattern[($row + $column) % $pattern.Count]
                        $bar = [System.Drawing.Rectangle]::new(([int]($width * $columns[$column])), $y, ([int]($width * $span[$column] * $percent / 100)), 14)
                        Write-PSBarUiShimmer -Graphics $graphics -Bounds $bar -Phase $phase -Base $tag.Base -Shine $tag.Shine
                    }
                    $row++
                }
                return
            }

            # Cards: three white cards with a frame, as the host list.
            $cardBrush = [System.Drawing.SolidBrush]::new($tag.Card)
            $pen = [System.Drawing.Pen]::new($tag.Border)
            try {
                foreach ($index in 0..2) {
                    $top = $index * 82
                    $graphics.FillRectangle($cardBrush, 0, $top, $width - 25, 72)
                    $graphics.DrawRectangle($pen, 0, $top, $width - 26, 71)
                    $bars = @(
                        @(16, ($top + 16), 150, 16),
                        @(16, ($top + 42), 110, 12),
                        @(240, ($top + 30), 60, 14),
                        @(340, ($top + 30), 110, 14),
                        @(480, ($top + 30), 30, 14),
                        @(560, ($top + 30), [int](($width - 620) * $pattern[$index] / 100), 14)
                    )
                    foreach ($spec in $bars) {
                        if ($spec[2] -le 0) { continue }
                        $bar = [System.Drawing.Rectangle]::new($spec[0], $spec[1], $spec[2], $spec[3])
                        Write-PSBarUiShimmer -Graphics $graphics -Bounds $bar -Phase $phase -Base $tag.Base -Shine $tag.Shine
                    }
                }
            }
            finally {
                $cardBrush.Dispose()
                $pen.Dispose()
            }
        })
    $panel
}
