function Select-PSBarUiSegment {
    <#
    .SYNOPSIS
        Chooses an option in a row of filter buttons, marks it, and runs its OnChange.

    .DESCRIPTION
        The button of -Value becomes dark with white letters
        (SegmentActive, SegmentActiveText); the other buttons are white with
        dark letters and a light grey under the mouse. The Tag of the row
        remembers the choice (Selected).

        Without -Silent, and only when the choice changed, the OnChange of
        the row runs with its Context: that is where the tab shows its data
        again with the new filter. An unknown value is ignored.

    .PARAMETER Segment
        The row of New-PSBarUiSegment.

    .PARAMETER Value
        The text of the option to choose.

    .PARAMETER Silent
        Only mark the option; do not run OnChange.

    .EXAMPLE
        Select-PSBarUiSegment -Segment $state.Filter -Value 'Problemen'
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Only changes controls in the window; nothing outside the process changes.')]
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$Segment,

        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Value,

        [switch]$Silent
    )

    $known = @($Segment.Controls | ForEach-Object { [string]$_.Tag })
    if ($known -notcontains $Value) { return }
    $changed = ([string]$Segment.Tag['Selected'] -ne $Value)
    $Segment.Tag['Selected'] = $Value

    foreach ($button in $Segment.Controls) {
        if ([string]$button.Tag -eq $Value) {
            $button.BackColor = Get-PSBarUiColor -Name SegmentActive
            $button.ForeColor = Get-PSBarUiColor -Name SegmentActiveText
            $button.FlatAppearance.MouseOverBackColor = Get-PSBarUiColor -Name SegmentActive
            $button.FlatAppearance.MouseDownBackColor = Get-PSBarUiColor -Name SegmentActive
        }
        else {
            $button.BackColor = Get-PSBarUiColor -Name Surface
            $button.ForeColor = Get-PSBarUiColor -Name Text
            $button.FlatAppearance.MouseOverBackColor = Get-PSBarUiColor -Name SecondaryHover
            $button.FlatAppearance.MouseDownBackColor = Get-PSBarUiColor -Name SecondaryPressed
        }
    }

    if ($changed -and -not $Silent -and ($null -ne $Segment.Tag['OnChange'])) {
        & $Segment.Tag['OnChange'] $Segment.Tag['Context']
    }
}
