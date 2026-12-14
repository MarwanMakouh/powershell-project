function Show-PSBarUiQuestion {
    <#
    .SYNOPSIS
        Asks a yes/no question in a message box.

    .DESCRIPTION
        A thin wrapper around System.Windows.Forms.MessageBox with the
        buttons Yes and No, so the dashboard (and its tests, with a mock)
        does not call the dialog directly. No is the default button: an
        action that sends something out must be chosen on purpose.

        Returns $true for Yes, $false for No or when the box is closed.

    .PARAMETER Text
        The question.

    .PARAMETER Title
        The title of the box. Default: PSBar.

    .PARAMETER Owner
        The window the box belongs to. Optional.

    .EXAMPLE
        if (Show-PSBarUiQuestion -Text 'Het voorstel mailen?') { ... }
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Text,

        [ValidateNotNullOrEmpty()]
        [string]$Title = 'PSBar',

        [object]$Owner
    )

    $buttons = [System.Windows.Forms.MessageBoxButtons]::YesNo
    $icon    = [System.Windows.Forms.MessageBoxIcon]::Question
    $default = [System.Windows.Forms.MessageBoxDefaultButton]::Button2
    if ($null -ne $Owner) {
        $answer = [System.Windows.Forms.MessageBox]::Show($Owner, $Text, $Title, $buttons, $icon, $default)
    }
    else {
        $answer = [System.Windows.Forms.MessageBox]::Show($Text, $Title, $buttons, $icon, $default)
    }
    $answer -eq [System.Windows.Forms.DialogResult]::Yes
}
