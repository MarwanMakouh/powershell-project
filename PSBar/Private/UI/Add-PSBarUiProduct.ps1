function Add-PSBarUiProduct {
    <#
    .SYNOPSIS
        Adds the product of the panel Nieuw product to the catalog with New-PSBarProduct.

    .DESCRIPTION
        Checks the fields once more (Update-PSBarProductPanel); when they
        are right, New-PSBarProduct runs in the background with the
        parameters of ConvertFrom-PSBarProductForm. New-PSBarProduct checks
        the role Manager and the central host itself, like at the console.

          - an error: shown with Show-PSBarUiError; the panel stays open
            with what was typed, so it can be corrected
          - done: the panel closes, the status bar names the product, and
            the stock is read again (Import-PSBarStockGrid); the new product
            shows as never counted

        While it runs, Toevoegen is disabled.

    .PARAMETER State
        The hashtable of the tab Voorraad, with ProductPanel.

    .EXAMPLE
        Add-PSBarUiProduct -State $page.Tag
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [hashtable]$State
    )

    $panel = $State['ProductPanel']
    if ($null -eq $panel) { return }
    $check = Update-PSBarProductPanel -Panel $panel
    if (-not $check.IsValid) { return }

    $parameter = $check.Parameter
    Set-PSBarUiLastAction -Form $State.Form -Text "Bezig met het product $($parameter.Name) toevoegen..."
    Invoke-PSBarUiBackground -Control $panel.Controls['ProductButtons'].Controls['ProductAdd'] -Form $State.Form `
        -Context @{ State = $State; Name = $parameter.Name } -ArgumentList @(, $parameter) -ScriptBlock {
        param ($product)
        New-PSBarProduct @product -Confirm:$false -ErrorAction Stop
    } -OnComplete {
        param ($Result, $ErrorRecord, $Context)
        if ($null -ne $ErrorRecord) {
            Show-PSBarUiError -ErrorRecord $ErrorRecord -Action "Het product $($Context.Name) toevoegen" -Form $Context.State.Form
            return
        }
        # The name as New-PSBarProduct stored it.
        $name = $Context.Name
        $added = @($Result) | Select-Object -First 1
        if (($null -ne $added) -and -not [string]::IsNullOrEmpty([string]$added.Name)) { $name = [string]$added.Name }
        Hide-PSBarProductPanel -State $Context.State
        Set-PSBarUiLastAction -Form $Context.State.Form -Text "Product $name toegevoegd"
        Import-PSBarStockGrid -State $Context.State
    }
}
