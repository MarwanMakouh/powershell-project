function Set-PSBarUiSummary {
    <#
    .SYNOPSIS
        Fills in the figures of a summary bar of the dashboard.

    .DESCRIPTION
        For every key of -Value, the label Summary<key> in the bar (made by
        New-PSBarUiSummaryBar) gets the value as text. A key without a label
        is skipped, so a summary function can return a figure that one tab
        does not show.

        The values come from the pure functions Get-PSBarCountSummary,
        Get-PSBarStockSummary, Get-PSBarOrderSummary and
        Get-PSBarStatusSummary.

    .PARAMETER Bar
        The summary bar (the panel New-PSBarUiSummaryBar returned).

    .PARAMETER Value
        The figures: key = the Name of a figure, value = its text.

    .EXAMPLE
        Set-PSBarUiSummary -Bar $State.Summary -Value (Get-PSBarStatusSummary -Result $State.Results)
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Only changes the text of labels in the window; nothing outside the process changes.')]
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$Bar,

        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [System.Collections.IDictionary]$Value
    )

    foreach ($key in @($Value.Keys)) {
        $found = $Bar.Controls.Find("Summary$key", $true)
        if ($found.Count -gt 0) { $found[0].Text = [string]$Value[$key] }
    }
}
