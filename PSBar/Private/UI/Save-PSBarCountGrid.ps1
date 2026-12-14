function Save-PSBarCountGrid {
    <#
    .SYNOPSIS
        Saves the filled-in rows of the tab Tellen as one stock count.

    .DESCRIPTION
        What the button Opslaan does:

          1. ends the edit of the current cell, so its text is kept
          2. converts every row with ConvertFrom-PSBarCountGrid; empty cells
             are skipped. A wrong cell (should not happen: Opslaan is then
             disabled) or no filled-in cell at all gives a message and
             nothing is saved
          3. pipes the valid rows to New-PSBarStockCount: one count, saved in
             one transaction
          4. after success: a confirmation with the number of counted
             products, Vorige telling gets the new quantity and Nieuwe
             telling is emptied

        An error of New-PSBarStockCount is shown with Show-PSBarUiError; the
        typed values stay, so the user can correct them.

    .PARAMETER Grid
        The grid of the tab Tellen.

    .PARAMETER Form
        The dashboard window.

    .EXAMPLE
        Save-PSBarCountGrid -Grid $grid -Form $form
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$Grid,

        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$Form
    )

    $null = $Grid.EndEdit()
    $rows = foreach ($row in $Grid.Rows) {
        [PSCustomObject]@{ ProductName = [string]$row.Cells['Product'].Value; Text = [string]$row.Cells['NewCount'].Value }
    }
    $converted = ConvertFrom-PSBarCountGrid -Row @($rows)

    if (@($converted.Invalid).Count -gt 0) {
        $first = $converted.Invalid[0]
        Show-PSBarUiMessage -Icon Warning -Owner $Form -Text "Verbeter eerst de rode cel(len). $($first.ProductName): $($first.Reason)"
        return
    }
    if (@($converted.Valid).Count -eq 0) {
        Show-PSBarUiMessage -Icon Information -Owner $Form -Text 'Er is niets ingevuld. Typ het getelde aantal in de kolom Nieuwe telling.'
        return
    }

    $Form.UseWaitCursor = $true
    try {
        $null = $converted.Valid | New-PSBarStockCount -Confirm:$false -ErrorAction Stop
    }
    catch {
        $Form.UseWaitCursor = $false
        Show-PSBarUiError -ErrorRecord $_ -Action 'De telling opslaan' -Form $Form
        return
    }
    $Form.UseWaitCursor = $false

    # The saved quantity is now the previous count; the input is emptied.
    $saved = @{}
    foreach ($line in $converted.Valid) { $saved[$line.ProductName] = $line.Quantity }
    foreach ($row in $Grid.Rows) {
        $name = [string]$row.Cells['Product'].Value
        if ($saved.ContainsKey($name)) {
            $row.Cells['Previous'].Value = [string]$saved[$name]
            $row.Cells['NewCount'].Value = ''
        }
    }

    $count = @($converted.Valid).Count
    Set-PSBarUiLastAction -Form $Form -Text "Telling opgeslagen ($count product(en))"
    Show-PSBarUiMessage -Icon Information -Owner $Form -Text "De telling is opgeslagen: $count product(en) geteld."
}
