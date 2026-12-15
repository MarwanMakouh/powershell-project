function Show-PSBarDeliveryDialog {
    <#
    .SYNOPSIS
        Asks for one delivery: a product from a list and a quantity.

    .DESCRIPTION
        A small window of the tab Tellen with a drop-down list of the
        products and a number field (1 to 10000, the range of
        Add-PSBarDelivery), with the buttons Registreren and Annuleren. The
        number field only accepts whole numbers, so no extra check is
        needed. Large letters, like the tab.

        Returns an object with ProductName and Quantity when the user clicks
        Registreren, nothing when the user cancels. Registers nothing itself:
        Add-PSBarUiDelivery does that.

    .PARAMETER ProductName
        The products in the list, in this order.

    .PARAMETER Owner
        The dashboard window: the small window opens in its middle.

    .EXAMPLE
        $choice = Show-PSBarDeliveryDialog -ProductName 'Cola', 'Water' -Owner $form
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string[]]$ProductName,

        [object]$Owner
    )

    $font = New-Object -TypeName System.Drawing.Font -ArgumentList (Get-PSBarUiTheme).FontName, 14
    $dialog = New-Object -TypeName System.Windows.Forms.Form
    $dialog.Text            = 'Levering registreren'
    $dialog.Font            = $font
    $dialog.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
    $dialog.MaximizeBox     = $false
    $dialog.MinimizeBox     = $false
    $dialog.ShowInTaskbar   = $false
    $dialog.StartPosition   = [System.Windows.Forms.FormStartPosition]::CenterParent
    $dialog.ClientSize      = New-Object -TypeName System.Drawing.Size -ArgumentList 460, 270
    $dialog.BackColor       = Get-PSBarUiColor -Name Surface
    $dialog.ForeColor       = Get-PSBarUiColor -Name Text

    $productLabel = New-Object -TypeName System.Windows.Forms.Label
    $productLabel.Text     = 'Product'
    $productLabel.AutoSize = $true
    $productLabel.Location = New-Object -TypeName System.Drawing.Point -ArgumentList 20, 20

    $product = New-Object -TypeName System.Windows.Forms.ComboBox
    $product.Name          = 'DeliveryProduct'
    $product.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
    $product.Location      = New-Object -TypeName System.Drawing.Point -ArgumentList 20, 55
    $product.Width         = 420
    $product.FlatStyle     = [System.Windows.Forms.FlatStyle]::Flat
    $product.Items.AddRange([object[]]$ProductName)
    $product.SelectedIndex = 0

    $quantityLabel = New-Object -TypeName System.Windows.Forms.Label
    $quantityLabel.Text     = 'Aantal'
    $quantityLabel.AutoSize = $true
    $quantityLabel.Location = New-Object -TypeName System.Drawing.Point -ArgumentList 20, 110

    $quantity = New-Object -TypeName System.Windows.Forms.NumericUpDown
    $quantity.Name     = 'DeliveryQuantity'
    $quantity.Minimum  = 1
    $quantity.Maximum  = 10000
    $quantity.Value    = 1
    $quantity.Location = New-Object -TypeName System.Drawing.Point -ArgumentList 20, 145
    $quantity.Width    = 160

    $ok = New-Object -TypeName System.Windows.Forms.Button
    $ok.Text         = 'Registreren'
    $ok.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $ok.Location     = New-Object -TypeName System.Drawing.Point -ArgumentList 170, 205
    $ok.Size         = New-Object -TypeName System.Drawing.Size -ArgumentList 150, 46

    $cancel = New-Object -TypeName System.Windows.Forms.Button
    $cancel.Text         = 'Annuleren'
    $cancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $cancel.Location     = New-Object -TypeName System.Drawing.Point -ArgumentList 330, 205
    $cancel.Size         = New-Object -TypeName System.Drawing.Size -ArgumentList 110, 46

    Set-PSBarUiButtonStyle -Button $ok -Kind Primary
    Set-PSBarUiButtonStyle -Button $cancel
    $dialog.Controls.AddRange([System.Windows.Forms.Control[]]@($productLabel, $product, $quantityLabel, $quantity, $ok, $cancel))
    $dialog.AcceptButton = $ok
    $dialog.CancelButton = $cancel

    try {
        if ($null -ne $Owner) { $answer = $dialog.ShowDialog($Owner) } else { $answer = $dialog.ShowDialog() }
        if (($answer -eq [System.Windows.Forms.DialogResult]::OK) -and ($null -ne $product.SelectedItem)) {
            [PSCustomObject]@{ ProductName = [string]$product.SelectedItem; Quantity = [int]$quantity.Value }
        }
    }
    finally {
        $dialog.Dispose()
    }
}
