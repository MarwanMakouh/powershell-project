function Update-PSBarUiNavigation {
    <#
    .SYNOPSIS
        Colours the navigation buttons: the button of the visible tab page blue, the others grey.

    .DESCRIPTION
        Goes over the buttons of the navigation row (New-PSBarUiNavigation),
        which the TabControl keeps in its Tag:

          the visible page   white letters on the accent colour
          the other pages    dark letters on the background colour, and a
                             light grey under the mouse

        The letters keep the same size and weight, so the buttons do not
        move when the page changes.

        Called after a click on a navigation button and by the
        SelectedIndexChanged event of the TabControl.

    .PARAMETER TabControl
        The TabControl of the dashboard, with the navigation row in its Tag.

    .EXAMPLE
        Update-PSBarUiNavigation -TabControl $form.Controls['Tabs']
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Only changes the look of controls in the window; nothing outside the process changes.')]
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$TabControl
    )

    if (-not ($TabControl.Tag -is [hashtable]) -or ($null -eq $TabControl.Tag['Navigation'])) { return }

    $selected = $TabControl.SelectedTab
    foreach ($button in $TabControl.Tag['Navigation'].Controls) {
        if (-not ($button.Tag -is [hashtable])) { continue }
        if ($button.Tag['Page'] -eq $selected) {
            $button.BackColor = Get-PSBarUiColor -Name Accent
            $button.ForeColor = Get-PSBarUiColor -Name AccentText
            $button.FlatAppearance.MouseOverBackColor = Get-PSBarUiColor -Name AccentHover
            $button.FlatAppearance.MouseDownBackColor = Get-PSBarUiColor -Name AccentPressed
        }
        else {
            $button.BackColor = Get-PSBarUiColor -Name Background
            $button.ForeColor = Get-PSBarUiColor -Name Text
            $button.FlatAppearance.MouseOverBackColor = Get-PSBarUiColor -Name SecondaryHover
            $button.FlatAppearance.MouseDownBackColor = Get-PSBarUiColor -Name SecondaryPressed
        }
    }
}
