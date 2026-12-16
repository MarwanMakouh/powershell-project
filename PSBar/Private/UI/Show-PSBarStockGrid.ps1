function Show-PSBarStockGrid {
    <#
    .SYNOPSIS
        Shows the stock lines of the tab Voorraad, filtered and coloured.

    .DESCRIPTION
        Fills the table from the lines in the state of the tab:

          - with the list Locatie (central host): only the chosen location,
            or every location with 'Alle'
          - with Enkel onder minimum: only the lines that are Below
          - every row gets its colour from Get-PSBarStockRowStyle: red for
            Below, grey for NoCount (the stock shows '?': it is unknown)

        Reads no data itself; Import-PSBarStockGrid does that.

    .PARAMETER State
        The hashtable of the tab Voorraad (see New-PSBarStockTab).

    .EXAMPLE
        Show-PSBarStockGrid -State $page.Tag
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [hashtable]$State
    )

    $location = 'Alle'
    if ($null -ne $State['LocationFilter']) { $location = [string]$State.LocationFilter.Tag['Selected'] }
    $belowOnly = ($null -ne $State['BelowFilter']) -and ([string]$State.BelowFilter.Tag['Selected'] -eq 'Onder minimum')
    $search = [string]$State['Search']
    $colours = @{ Below = 'Danger'; NoCount = 'Neutral' }

    $grid = $State.Grid
    $grid.SuspendLayout()
    try {
        $grid.Rows.Clear()
        foreach ($line in @($State.Lines)) {
            if (($location -ne 'Alle') -and ($location -ne '') -and -not ([string]$line.Location -ieq $location)) { continue }
            $style = Get-PSBarStockRowStyle -Line $line
            if ($belowOnly -and ($style -ne 'Below')) { continue }
            if (-not (Test-PSBarUiSearchMatch -Text ([string]$line.Product) -Search $search)) { continue }

            $stock = '?'
            if ($style -ne 'NoCount') { $stock = [string]$line.CurrentStock }
            $index = $grid.Rows.Add(
                [string]$line.Location, [string]$line.Product, [string]$line.Category,
                (ConvertTo-PSBarUiLocalTime -Value $line.LastCountUtc), [string]$line.LastCountQuantity,
                [string]$line.DeliveredSince, $stock, [string]$line.MinStock)
            if ($colours.ContainsKey($style)) { Set-PSBarUiRowColor -Row $grid.Rows[$index] -Color $colours[$style] }
        }
        # No row selected after loading: a selection would hide the colour of the first row.
        $grid.ClearSelection()
        # The figures count every line that was read, not only the visible ones.
        if ($null -ne $State['Summary']) {
            Set-PSBarUiSummary -Bar $State.Summary -Value (Get-PSBarStockSummary -Line @($State.Lines) -IsCentral:([bool]$State['IsCentral']))
        }
    }
    finally {
        $grid.ResumeLayout()
    }
}
