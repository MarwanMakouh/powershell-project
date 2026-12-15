function Set-PSBarUiButtonStyle {
    <#
    .SYNOPSIS
        Gives a button of the dashboard its flat look: the main action in blue, the others white.

    .DESCRIPTION
        Two kinds of buttons, so the eye finds the main action of a tab
        first:

          Primary    the main action (Opslaan, Mailen naar verantwoordelijke,
                     Synchroniseren nu, Registreren, Herstellen): white
                     letters on the accent colour
          Secondary  every other button: dark letters on white, with a thin
                     grey border

        Both are flat (FlatStyle Flat), get a darker colour under the mouse
        and while pressed, and a hand as cursor.

        A disabled flat button keeps its background colour; Windows only
        greys out the text. A blue Opslaan that cannot be clicked would
        still look clickable. So the button gets the grey Disabled colour as
        long as it is disabled: the EnabledChanged event switches the
        colour, also when a parent panel is disabled during background work.
        That handler holds the colours itself (GetNewClosure), because the
        Tag of a button is already used by the tabs.

    .PARAMETER Button
        The button.

    .PARAMETER Kind
        Primary or Secondary. Default: Secondary.

    .EXAMPLE
        Set-PSBarUiButtonStyle -Button $saveButton -Kind Primary

    .EXAMPLE
        Set-PSBarUiButtonStyle -Button $refreshButton
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Only changes the look of a control in the window; nothing outside the process changes.')]
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$Button,

        [ValidateSet('Primary', 'Secondary')]
        [string]$Kind = 'Secondary'
    )

    if ($Kind -eq 'Primary') {
        $back    = Get-PSBarUiColor -Name Accent
        $fore    = Get-PSBarUiColor -Name AccentText
        $hover   = Get-PSBarUiColor -Name AccentHover
        $pressed = Get-PSBarUiColor -Name AccentPressed
        $border  = $back
    }
    else {
        $back    = Get-PSBarUiColor -Name Surface
        $fore    = Get-PSBarUiColor -Name Text
        $hover   = Get-PSBarUiColor -Name SecondaryHover
        $pressed = Get-PSBarUiColor -Name SecondaryPressed
        $border  = Get-PSBarUiColor -Name Border
    }
    $disabledBack = Get-PSBarUiColor -Name Disabled

    $Button.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $Button.FlatAppearance.BorderSize         = 1
    $Button.FlatAppearance.BorderColor        = $border
    $Button.FlatAppearance.MouseOverBackColor = $hover
    $Button.FlatAppearance.MouseDownBackColor = $pressed
    $Button.ForeColor = $fore
    $Button.Cursor    = [System.Windows.Forms.Cursors]::Hand
    $Button.UseVisualStyleBackColor = $false

    if ($Button.Enabled) { $Button.BackColor = $back } else { $Button.BackColor = $disabledBack }
    $Button.Add_EnabledChanged({
            param ($source)
            if ($source.Enabled) { $source.BackColor = $back } else { $source.BackColor = $disabledBack }
        }.GetNewClosure())
}
