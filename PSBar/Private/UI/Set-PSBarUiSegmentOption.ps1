function Set-PSBarUiSegmentOption {
    <#
    .SYNOPSIS
        Replaces the buttons of a row of filter buttons, and keeps the choice when it still exists.

    .DESCRIPTION
        Removes the old buttons and makes one flat button per option. The
        chosen text stays chosen when it is still one of the options;
        otherwise the first option becomes the choice, without running
        OnChange (the caller shows its data right after).

        A click on a button calls Select-PSBarUiSegment, which marks it and
        runs OnChange.

    .PARAMETER Segment
        The row of New-PSBarUiSegment.

    .PARAMETER Option
        The new choices, in order.

    .EXAMPLE
        Set-PSBarUiSegmentOption -Segment $State.LocationFilter -Option (Get-PSBarUiFilterOption -Value $locations)
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Only changes controls in the window; nothing outside the process changes.')]
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$Segment,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string[]]$Option
    )

    $font = New-Object -TypeName System.Drawing.Font -ArgumentList (Get-PSBarUiTheme).FontName, 10
    $Segment.SuspendLayout()
    try {
        foreach ($old in @($Segment.Controls)) {
            $Segment.Controls.Remove($old)
            $old.Dispose()
        }
        foreach ($text in $Option) {
            $button = New-Object -TypeName System.Windows.Forms.Button
            $button.Name      = "$($Segment.Name)_$text"
            $button.Text      = $text
            $button.Tag       = $text
            $button.Font      = $font
            $button.AutoSize  = $true
            $button.MinimumSize = New-Object -TypeName System.Drawing.Size -ArgumentList 64, 34
            $button.Margin    = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 0, 3, 0, 3
            $button.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
            $button.FlatAppearance.BorderSize  = 1
            $button.FlatAppearance.BorderColor = Get-PSBarUiColor -Name Border
            $button.Cursor    = [System.Windows.Forms.Cursors]::Hand
            $button.UseVisualStyleBackColor = $false
            $button.Add_Click({
                    param ($source)
                    Select-PSBarUiSegment -Segment $source.Parent -Value ([string]$source.Tag)
                })
            $Segment.Controls.Add($button)
        }
    }
    finally {
        $Segment.ResumeLayout()
    }

    $keep = [string]$Segment.Tag['Selected']
    if (@($Option) -notcontains $keep) { $keep = $Option[0] }
    Select-PSBarUiSegment -Segment $Segment -Value $keep -Silent
}
