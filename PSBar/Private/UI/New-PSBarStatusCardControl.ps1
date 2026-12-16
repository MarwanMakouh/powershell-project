function New-PSBarStatusCardControl {
    <#
    .SYNOPSIS
        Makes one white card of the host list on the tab Status.

    .DESCRIPTION
        A white panel of 72 pixels high with a thin grey frame (drawn in the
        Paint event), without a coloured stripe: the status in the second
        line and the message say enough. From left to right:

          the host name in bold, and below it the kind and the status
          PSBAR         the version
          LAATSTE SYNC  the latest synchronization in local time
          DRIFT         the number of differences
          the message   red for Unreachable, orange for Warning, otherwise
                        dark (DangerText, WarningText, Text)

        The labels of the values are named HostCardVersion, HostCardSync,
        HostCardDrift and HostCardMessage, so a test can find them. The
        width follows the list (Show-PSBarStatusList).

    .PARAMETER Card
        One object of Get-PSBarStatusCard.

    .EXAMPLE
        $list.Controls.Add((New-PSBarStatusCardControl -Card $card))
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Only creates controls in memory; nothing outside the process changes.')]
    [CmdletBinding()]
    [OutputType([System.Object])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$Card
    )

    $fontName  = (Get-PSBarUiTheme).FontName
    $keyFont   = New-Object -TypeName System.Drawing.Font -ArgumentList $fontName, 7, ([System.Drawing.FontStyle]::Bold)
    $valueFont = New-Object -TypeName System.Drawing.Font -ArgumentList $fontName, 11, ([System.Drawing.FontStyle]::Bold)
    $muted = Get-PSBarUiColor -Name MutedText
    $text  = Get-PSBarUiColor -Name Text

    $panel = New-Object -TypeName System.Windows.Forms.Panel
    $panel.Name      = "HostCard$($Card.HostName)"
    $panel.Height    = 72
    $panel.Width     = 600
    $panel.Margin    = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 0, 0, 0, 10
    $panel.BackColor = Get-PSBarUiColor -Name Surface
    $panel.Tag       = @{ Card = $Card; Border = Get-PSBarUiColor -Name Border }
    $panel.Add_Paint({
            param ($source, $paintArgs)
            $pen = New-Object -TypeName System.Drawing.Pen -ArgumentList $source.Tag.Border
            try { $paintArgs.Graphics.DrawRectangle($pen, 0, 0, $source.Width - 1, $source.Height - 1) }
            finally { $pen.Dispose() }
        })

    $layout = New-Object -TypeName System.Windows.Forms.TableLayoutPanel
    $layout.Dock        = [System.Windows.Forms.DockStyle]::Fill
    $layout.Padding     = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 16, 10, 16, 10
    $layout.ColumnCount = 5
    $layout.RowCount    = 1
    foreach ($width in 210, 100, 140, 70) {
        $null = $layout.ColumnStyles.Add((New-Object -TypeName System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute), $width))
    }
    $null = $layout.ColumnStyles.Add((New-Object -TypeName System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent), 100))
    $null = $layout.RowStyles.Add((New-Object -TypeName System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent), 100))

    # A column with a small grey caption above a value.
    $makePair = {
        param ([string]$Caption, [string]$Value, [string]$Name, [object]$CaptionFont, [object]$ValueFont, [object]$CaptionColor, [object]$ValueColor)
        $pair = New-Object -TypeName System.Windows.Forms.Panel
        $pair.Dock   = [System.Windows.Forms.DockStyle]::Fill
        $pair.Margin = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 0
        $top = New-Object -TypeName System.Windows.Forms.Label
        $top.Text      = $Caption
        $top.AutoSize  = $true
        $top.Font      = $CaptionFont
        $top.ForeColor = $CaptionColor
        $top.Location  = New-Object -TypeName System.Drawing.Point -ArgumentList 0, 4
        $bottom = New-Object -TypeName System.Windows.Forms.Label
        $bottom.Name      = $Name
        $bottom.Text      = $Value
        $bottom.AutoSize  = $true
        $bottom.Font      = $ValueFont
        $bottom.ForeColor = $ValueColor
        $bottom.Location  = New-Object -TypeName System.Drawing.Point -ArgumentList 0, 22
        $pair.Controls.AddRange([System.Windows.Forms.Control[]]@($top, $bottom))
        $pair
    }

    $nameFont = New-Object -TypeName System.Drawing.Font -ArgumentList $fontName, 12, ([System.Drawing.FontStyle]::Bold)
    $kindFont = New-Object -TypeName System.Drawing.Font -ArgumentList $fontName, 9
    $hostPart = New-Object -TypeName System.Windows.Forms.Panel
    $hostPart.Dock   = [System.Windows.Forms.DockStyle]::Fill
    $hostPart.Margin = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 0
    $hostName = New-Object -TypeName System.Windows.Forms.Label
    $hostName.Name      = 'HostCardName'
    $hostName.Text      = [string]$Card.HostName
    $hostName.AutoSize  = $true
    $hostName.Font      = $nameFont
    $hostName.ForeColor = $text
    $hostName.Location  = New-Object -TypeName System.Drawing.Point -ArgumentList 0, 2
    $kind = New-Object -TypeName System.Windows.Forms.Label
    $kind.Name      = 'HostCardKind'
    $kind.Text      = [string]$Card.Kind
    $kind.AutoSize  = $true
    $kind.Font      = $kindFont
    $kind.ForeColor = $muted
    $kind.Location  = New-Object -TypeName System.Drawing.Point -ArgumentList 1, 28
    $hostPart.Controls.AddRange([System.Windows.Forms.Control[]]@($hostName, $kind))

    $messageColour = $text
    if ($Card.Tone -eq 'Danger') { $messageColour = Get-PSBarUiColor -Name DangerText }
    elseif ($Card.Tone -eq 'Warning') { $messageColour = Get-PSBarUiColor -Name WarningText }
    $message = New-Object -TypeName System.Windows.Forms.Label
    $message.Name         = 'HostCardMessage'
    $message.Text         = [string]$Card.Message
    $message.Dock         = [System.Windows.Forms.DockStyle]::Fill
    $message.TextAlign    = [System.Drawing.ContentAlignment]::MiddleLeft
    $message.AutoEllipsis = $true
    $message.Font         = New-Object -TypeName System.Drawing.Font -ArgumentList $fontName, 10
    $message.ForeColor    = $messageColour

    $layout.Controls.Add($hostPart, 0, 0)
    $layout.Controls.Add((& $makePair 'PSBAR' ([string]$Card.Version) 'HostCardVersion' $keyFont $valueFont $muted $text), 1, 0)
    $layout.Controls.Add((& $makePair 'LAATSTE SYNC' ([string]$Card.LastSync) 'HostCardSync' $keyFont $valueFont $muted $text), 2, 0)
    $layout.Controls.Add((& $makePair 'DRIFT' ([string]$Card.Drift) 'HostCardDrift' $keyFont $valueFont $muted $text), 3, 0)
    $layout.Controls.Add($message, 4, 0)

    $panel.Controls.Add($layout)
    $panel
}
