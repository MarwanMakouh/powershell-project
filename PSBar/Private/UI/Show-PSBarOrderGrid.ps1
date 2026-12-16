function Show-PSBarOrderGrid {
    <#
    .SYNOPSIS
        Shows the lines of the order proposal in the tab Bestellen, filtered on supplier and location.

    .DESCRIPTION
        Filters the lines in the state of the tab with Select-PSBarOrderLine
        and the two drop-down lists, and fills the table. The column
        Activiteiten is only visible when the lines have the property
        PlannedActivities (Get-PSBarOrderProposal of version 1.1.0 or newer).
        The warnings of the last fetch are shown under the table.

        Returns nothing; Get-PSBarUiOrderLine gives the same visible lines to
        the export and the mail.

    .PARAMETER State
        The hashtable of the tab Bestellen (see New-PSBarOrderTab).

    .EXAMPLE
        Show-PSBarOrderGrid -State $page.Tag
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [hashtable]$State
    )

    $visible = @(Get-PSBarUiOrderLine -State $State)
    $first = @($State.Lines) | Select-Object -First 1
    $hasActivities = ($null -ne $first) -and ($null -ne $first.PSObject.Properties['PlannedActivities'])

    $grid = $State.Grid
    $grid.Columns['PlannedActivities'].Visible = $hasActivities
    $grid.SuspendLayout()
    try {
        $grid.Rows.Clear()
        foreach ($line in $visible) {
            $activities = ''
            if ($hasActivities) { $activities = [string]$line.PlannedActivities }
            $null = $grid.Rows.Add(
                [string]$line.Supplier, [string]$line.Location, [string]$line.Product, [string]$line.CurrentStock,
                [string]$line.AvgPerDay, [string]$line.PackSize, [string]$line.Packs, [string]$line.OrderQuantity,
                [string]$line.Reason, $activities)
        }
        $grid.ClearSelection()
    }
    finally {
        $grid.ResumeLayout()
    }
    $State.WarningLabel.Text = (@($State.Warnings) -join [Environment]::NewLine)
    # The figures count every line of the proposal, not only the visible ones.
    if ($null -ne $State['Summary']) {
        Set-PSBarUiSummary -Bar $State.Summary -Value (Get-PSBarOrderSummary -Line @($State.Lines))
    }
}
