function Add-PSBarUiDelivery {
    <#
    .SYNOPSIS
        Registers one delivery from the tab Tellen.

    .DESCRIPTION
        What the button Levering registreren does: asks the product and the
        quantity with Show-PSBarDeliveryDialog (the products of the grid, in
        the same order), and registers it with Add-PSBarDelivery. After
        success a confirmation and the last action in the status bar; an
        error is shown with Show-PSBarUiError. Cancel does nothing.

        A delivery does not change the column Vorige telling: that is the
        last count. The stock itself (Voorraad) does go up.

    .PARAMETER Grid
        The grid of the tab Tellen, for the list of products.

    .PARAMETER Form
        The dashboard window.

    .EXAMPLE
        Add-PSBarUiDelivery -Grid $grid -Form $form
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

    $names = @(foreach ($row in $Grid.Rows) { [string]$row.Cells['Product'].Value })
    if ($names.Count -eq 0) {
        Show-PSBarUiMessage -Icon Information -Owner $Form -Text 'Er zijn geen producten. Klik eerst op Vernieuwen.'
        return
    }

    $choice = Show-PSBarDeliveryDialog -ProductName $names -Owner $Form
    if ($null -eq $choice) { return }

    try {
        $null = Add-PSBarDelivery -ProductName $choice.ProductName -Quantity $choice.Quantity -Confirm:$false -ErrorAction Stop
    }
    catch {
        Show-PSBarUiError -ErrorRecord $_ -Action 'De levering registreren' -Form $Form
        return
    }
    Set-PSBarUiLastAction -Form $Form -Text "Levering geregistreerd ($($choice.Quantity) x $($choice.ProductName))"
    Show-PSBarUiMessage -Icon Information -Owner $Form -Text "De levering is geregistreerd: $($choice.Quantity) x $($choice.ProductName)."
}
