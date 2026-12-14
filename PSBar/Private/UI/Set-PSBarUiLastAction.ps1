function Set-PSBarUiLastAction {
    <#
    .SYNOPSIS
        Shows the last action, with its time, in the status bar of the dashboard.

    .DESCRIPTION
        New-PSBarDashboardForm keeps the label of the status bar in the Tag of
        the window, so every tab can reach it through the window alone,
        without variables of other functions. The time is the local time of
        this computer, for the user; the log keeps UTC.

    .PARAMETER Form
        The dashboard window.

    .PARAMETER Text
        What happened, for example 'Telling opgeslagen'.

    .EXAMPLE
        Set-PSBarUiLastAction -Form $form -Text 'Voorraad vernieuwd'
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Only changes the text of a label in the window; nothing outside the process changes.')]
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$Form,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Text
    )

    if (($Form.Tag -is [hashtable]) -and ($null -ne $Form.Tag['LastAction'])) {
        $Form.Tag['LastAction'].Text = 'Laatste actie: {0:HH:mm:ss} {1}' -f (Get-Date), $Text
    }
}
