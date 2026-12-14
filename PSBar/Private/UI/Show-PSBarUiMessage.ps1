function Show-PSBarUiMessage {
    <#
    .SYNOPSIS
        Shows a message box with an OK button.

    .DESCRIPTION
        A thin wrapper around System.Windows.Forms.MessageBox, so the rest of
        the dashboard (and its tests, with a mock) does not call the dialog
        directly. Waits until the user clicks OK.

    .PARAMETER Text
        The message.

    .PARAMETER Title
        The title of the box. Default: PSBar.

    .PARAMETER Icon
        Information, Warning or Error. Default: Information.

    .PARAMETER Owner
        The window the box belongs to, so it stays in front of it. Optional.

    .EXAMPLE
        Show-PSBarUiMessage -Text 'The count was saved.'
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Text,

        [ValidateNotNullOrEmpty()]
        [string]$Title = 'PSBar',

        [ValidateSet('Information', 'Warning', 'Error')]
        [string]$Icon = 'Information',

        [object]$Owner
    )

    $buttons = [System.Windows.Forms.MessageBoxButtons]::OK
    $image   = [System.Windows.Forms.MessageBoxIcon]$Icon
    if ($null -ne $Owner) {
        $null = [System.Windows.Forms.MessageBox]::Show($Owner, $Text, $Title, $buttons, $image)
    }
    else {
        $null = [System.Windows.Forms.MessageBox]::Show($Text, $Title, $buttons, $image)
    }
}
