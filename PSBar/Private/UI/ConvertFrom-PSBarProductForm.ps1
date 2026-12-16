function ConvertFrom-PSBarProductForm {
    <#
    .SYNOPSIS
        Checks what was typed in the panel Nieuw product and turns it into the parameters of New-PSBarProduct.

    .DESCRIPTION
        A pure function, with its own tests. It uses the same limits as
        New-PSBarProduct, so the panel can show a wrong field while typing,
        before anything is sent:

          Name      2 to 60 characters, spaces around it removed
          Category  required, and one of -AllowedCategory when that is given
          Supplier  optional; '' or '(geen)' means no supplier
          PackSize  a whole number from 1 to 100
          MinStock  a whole number from 0 to 1000

        Returns an object with:

          IsValid    $true when every field is right
          Errors     a hashtable, field name -> Dutch reason, for every wrong
                     field
          Parameter  a hashtable for New-PSBarProduct (splatting), only when
                     IsValid; Supplier is left out when there is none

    .PARAMETER Name
        The name as typed.

    .PARAMETER Category
        The chosen category.

    .PARAMETER Supplier
        The chosen supplier, or '' or '(geen)'.

    .PARAMETER PackSize
        The number of pieces per pack, as typed.

    .PARAMETER MinStock
        The minimum stock, as typed.

    .PARAMETER AllowedCategory
        The categories of the configuration (Categories). Optional.

    .EXAMPLE
        ConvertFrom-PSBarProductForm -Name 'Leffe Blond 33cl' -Category 'Bier' -Supplier 'Brouwerij Het Anker' -PackSize '24' -MinStock '48'

    .EXAMPLE
        (ConvertFrom-PSBarProductForm -Name 'L' -Category 'Bier' -PackSize '24' -MinStock '2000').Errors

        Gives the reasons for Name and MinStock.
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSObject])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [AllowNull()]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [AllowNull()]
        [string]$Category,

        [AllowEmptyString()]
        [AllowNull()]
        [string]$Supplier = '',

        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [AllowNull()]
        [string]$PackSize,

        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [AllowNull()]
        [string]$MinStock,

        [AllowEmptyCollection()]
        [string[]]$AllowedCategory = @()
    )

    $errors = @{}

    $cleanName = ([string]$Name).Trim()
    if ($cleanName.Length -lt 2) { $errors['Name'] = 'Geef een naam van minstens 2 tekens.' }
    elseif ($cleanName.Length -gt 60) { $errors['Name'] = 'De naam mag hoogstens 60 tekens hebben.' }

    $cleanCategory = ([string]$Category).Trim()
    if ($cleanCategory -eq '') { $errors['Category'] = 'Kies een categorie.' }
    elseif ((@($AllowedCategory).Count -gt 0) -and -not (@($AllowedCategory) -contains $cleanCategory)) {
        $errors['Category'] = 'Deze categorie staat niet in de configuratie.'
    }

    $cleanSupplier = ([string]$Supplier).Trim()
    if ($cleanSupplier -eq '(geen)') { $cleanSupplier = '' }

    $pack = 0
    if (-not [int]::TryParse(([string]$PackSize).Trim(), [Globalization.NumberStyles]::None, [Globalization.CultureInfo]::InvariantCulture, [ref]$pack) -or ($pack -lt 1) -or ($pack -gt 100)) {
        $errors['PackSize'] = 'Kies een heel aantal van 1 tot 100.'
    }

    $minimum = 0
    if (-not [int]::TryParse(([string]$MinStock).Trim(), [Globalization.NumberStyles]::None, [Globalization.CultureInfo]::InvariantCulture, [ref]$minimum) -or ($minimum -gt 1000)) {
        $errors['MinStock'] = 'Kies een heel aantal van 0 tot 1000.'
    }

    $parameter = $null
    if ($errors.Count -eq 0) {
        $parameter = @{ Name = $cleanName; Category = $cleanCategory; PackSize = $pack; MinStock = $minimum }
        if ($cleanSupplier -ne '') { $parameter['Supplier'] = $cleanSupplier }
    }

    [PSCustomObject]@{
        IsValid   = ($errors.Count -eq 0)
        Errors    = $errors
        Parameter = $parameter
    }
}
