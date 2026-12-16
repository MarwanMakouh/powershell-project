function Show-PSBarProductPanel {
    <#
    .SYNOPSIS
        Opens the side panel Nieuw product on the tab Voorraad, with empty fields.

    .DESCRIPTION
        Reads the categories of the configuration and the suppliers
        (Get-PSBarSupplier) in the background, then:

          - fills Categorie and Leverancier ((geen) first)
          - empties Naam, and sets Stuks per verpakking to 1 and
            Minimumvoorraad to 0, the defaults of New-PSBarProduct
          - shows the panel, disables the table and the button
            + Nieuw product while it is open, and puts the cursor in Naam

        An error while reading is shown with Show-PSBarUiError, and the
        panel stays closed.

    .PARAMETER State
        The hashtable of the tab Voorraad, with ProductPanel.

    .EXAMPLE
        Show-PSBarProductPanel -State $page.Tag
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [hashtable]$State
    )

    if ($null -eq $State['ProductPanel']) { return }
    Invoke-PSBarUiBackground -Control $State['NewProductButton'] -Form $State.Form -Context $State -ScriptBlock {
        [PSCustomObject]@{
            Categories = @((Get-PSBarConfig -ErrorAction Stop).Categories)
            Suppliers  = @(Get-PSBarSupplier -ErrorAction Stop | ForEach-Object { [string]$_.Name })
        }
    } -OnComplete {
        param ($Result, $ErrorRecord, $Context)
        if ($null -ne $ErrorRecord) {
            Show-PSBarUiError -ErrorRecord $ErrorRecord -Action 'Het venster Nieuw product openen' -Form $Context.Form
            return
        }
        $answer = @($Result)[0]
        $panel = $Context.ProductPanel
        $panel.Tag['Categories'] = @($answer.Categories)

        $category = $panel.Controls['ProductCategory']
        $category.Items.Clear()
        $category.Items.AddRange([object[]]@($answer.Categories))
        if ($category.Items.Count -gt 0) { $category.SelectedIndex = 0 }
        $supplier = $panel.Controls['ProductSupplier']
        $supplier.Items.Clear()
        $supplier.Items.AddRange([object[]](@('(geen)') + @($answer.Suppliers | Sort-Object)))
        $supplier.SelectedIndex = 0
        $panel.Controls['ProductName'].Text     = ''
        $panel.Controls['ProductPackSize'].Text = '1'
        $panel.Controls['ProductMinStock'].Text = '0'
        $null = Update-PSBarProductPanel -Panel $panel

        $panel.Visible = $true
        $Context.Grid.Enabled = $false
        if ($null -ne $Context['NewProductButton']) { $Context.NewProductButton.Enabled = $false }
        $null = $panel.Controls['ProductName'].Focus()
    }
}
