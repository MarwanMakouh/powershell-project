function New-PSBarUiOrderTab {
    <#
    .SYNOPSIS
        Builds the tab 'Bestellen' of the dashboard.

    .DESCRIPTION
        The tab for the order proposal (Get-PSBarOrderProposal, Export-PSBarOrderProposal). For now an empty page with a placeholder: the
        content comes in a next step. Show-PSBarDashboard only calls this
        when Get-PSBarDashboardTab allows the tab for the role and HostRole.

        Gets the window, so the tab can later reach the status bar
        (Set-PSBarUiLastAction), show errors (Show-PSBarUiError) and run slow
        actions in the background (Invoke-PSBarUiBackground).

    .PARAMETER Form
        The dashboard window.

    .EXAMPLE
        $page = New-PSBarUiOrderTab -Form $form
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Only creates controls in memory; nothing outside the process changes.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Form',
        Justification = 'Part of the contract of every tab builder; the placeholder does not use it yet.')]
    [CmdletBinding()]
    [OutputType([System.Object])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$Form
    )

    New-PSBarUiTabPage -Name 'Order' -Title 'Bestellen' -Placeholder 'Hier zie je straks het bestelvoorstel en kan je het exporteren.'
}
