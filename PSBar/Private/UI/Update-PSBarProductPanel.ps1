function Update-PSBarProductPanel {
    <#
    .SYNOPSIS
        Checks the fields of the panel Nieuw product while the user types, and shows what is wrong.

    .DESCRIPTION
        Reads the five fields and gives them to the pure function
        ConvertFrom-PSBarProductForm, with the categories of the
        configuration. Then, per field:

          wrong   the reason in red below it, and a light red field
                  (an empty name only counts as wrong after typing in it,
                  so the panel does not open with an error)
          right   the grey hint with the limits, and a white field

        The preview shows the product as it will be in the order proposal,
        and Toevoegen is only enabled when every field is right.

    .PARAMETER Panel
        The panel of New-PSBarProductPanel.

    .EXAMPLE
        Update-PSBarProductPanel -Panel $State.ProductPanel
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Only changes what the window shows; nothing outside the process changes.')]
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSObject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$Panel
    )

    $value = @{}
    foreach ($key in 'Name', 'Category', 'Supplier', 'PackSize', 'MinStock') {
        $control = $Panel.Controls["Product$key"]
        if ($control -is [System.Windows.Forms.ComboBox]) { $value[$key] = [string]$control.SelectedItem }
        else { $value[$key] = [string]$control.Text }
    }
    $check = ConvertFrom-PSBarProductForm -Name $value.Name -Category $value.Category -Supplier $value.Supplier `
        -PackSize $value.PackSize -MinStock $value.MinStock -AllowedCategory @($Panel.Tag['Categories'])

    foreach ($key in 'Name', 'Category', 'Supplier', 'PackSize', 'MinStock') {
        $control = $Panel.Controls["Product$key"]
        $message = $Panel.Controls["Product$($key)Message"]
        $showError = $check.Errors.ContainsKey($key) -and -not (($key -eq 'Name') -and ($value.Name -eq ''))
        if ($showError) {
            $message.Text      = [string]$check.Errors[$key]
            $message.ForeColor = Get-PSBarUiColor -Name DangerText
            if ($control -is [System.Windows.Forms.TextBox]) { $control.BackColor = Get-PSBarUiColor -Name Danger }
        }
        else {
            $message.Text      = [string]$Panel.Tag['Hint'][$key]
            $message.ForeColor = Get-PSBarUiColor -Name MutedText
            if ($control -is [System.Windows.Forms.TextBox]) { $control.BackColor = Get-PSBarUiColor -Name Surface }
        }
    }

    $dot = " $([char]0x00B7) "
    $supplier = $value.Supplier
    if (($supplier -eq '') -or ($supplier -eq '(geen)')) { $supplier = 'geen leverancier' }
    $name = $value.Name.Trim()
    if ($name -eq '') { $name = '(naam)' }
    $minimum = $value.MinStock.Trim()
    if ($check.Errors.ContainsKey('MinStock')) { $minimum = 'eerst een geldig aantal' }
    $Panel.Controls['ProductPreview'].Text = "Voorbeeld in het bestelvoorstel$([Environment]::NewLine)" +
        "$name$dot$($value.Category)$dot$supplier$([Environment]::NewLine)per $($value.PackSize.Trim()) stuks$($dot)minimum $minimum"

    $Panel.Controls['ProductButtons'].Controls['ProductAdd'].Enabled = $check.IsValid
    $check
}
