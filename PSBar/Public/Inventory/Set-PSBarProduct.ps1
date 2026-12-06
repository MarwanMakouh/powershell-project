function Set-PSBarProduct {
    <#
    .SYNOPSIS
        Changes a product in the central catalog.

    .DESCRIPTION
        Changes only the properties that are given; the others keep their
        value. UpdatedUtc is always set to the current time, so the change
        reaches the endpoints with the next catalog import.

        The product is chosen with -Id, or from the pipeline:
          Get-PSBarProduct -Category Bier | Set-PSBarProduct -MinStock 24
        Only the Id is taken from the pipeline object; the new values always
        come from the parameters.

        Only on the central host, and only for the role Manager.

    .PARAMETER Id
        The Id (GUID) of the product. Also accepted from the pipeline.

    .PARAMETER Name
        New name, 2 to 60 characters.

    .PARAMETER Category
        New category, one of the Categories from the configuration.

    .PARAMETER Supplier
        Name of an existing supplier. An empty string removes the supplier.

    .PARAMETER PackSize
        New package size, 1 to 100.

    .PARAMETER MinStock
        New minimum stock, 0 to 1000.

    .PARAMETER Active
        $true to reactivate a product, $false to deactivate it.

    .PARAMETER PassThru
        Return the changed product.

    .EXAMPLE
        Set-PSBarProduct -Id $id -MinStock 48 -PassThru

        Changes only the minimum stock and returns the product.

    .EXAMPLE
        Get-PSBarProduct -Supplier 'Brouwerij Het Anker' | Set-PSBarProduct -PackSize 24 -WhatIf

        Shows which products would get a package size of 24.

    .NOTES
        Role:     Manager.
        Runs on:  The central host.
        Changes:  The Product row in the central database.

        The change reaches the bar locations with the next Sync-PSBarData.

    .LINK
        about_PSBar
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'commandName', Justification = 'PowerShell passes these five arguments to every ArgumentCompleter script block; the completer only needs wordToComplete.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'parameterName', Justification = 'PowerShell passes these five arguments to every ArgumentCompleter script block; the completer only needs wordToComplete.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'commandAst', Justification = 'PowerShell passes these five arguments to every ArgumentCompleter script block; the completer only needs wordToComplete.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'fakeBoundParameters', Justification = 'PowerShell passes these five arguments to every ArgumentCompleter script block; the completer only needs wordToComplete.')]
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType('PSBar.Product')]
    param (
        [Parameter(Mandatory = $true, ValueFromPipelineByPropertyName = $true)]
        [guid]$Id,

        [ValidateLength(2, 60)]
        [string]$Name,

        [ValidateScript({ $null = Resolve-PSBarCategory -Category $_; $true })]
        [ArgumentCompleter({
                param ($commandName, $parameterName, $wordToComplete, $commandAst, $fakeBoundParameters)
                Complete-PSBarCategory -WordToComplete $wordToComplete
            })]
        [string]$Category,

        [AllowEmptyString()]
        [string]$Supplier,

        [ValidateRange(1, 100)]
        [int]$PackSize,

        [ValidateRange(0, 1000)]
        [int]$MinStock,

        [bool]$Active,

        [switch]$PassThru
    )

    begin {
        Assert-PSBarHostRole -HostRole Central -Reason 'The catalog is managed centrally.'
        Assert-PSBarPermission -Role Manager
    }

    process {
        $productId = $Id.ToString()

        # Only the given properties. The column names are fixed text from this
        # list; every value is a SQL parameter.
        $setClauses = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $changes    = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $parameters = @{ Id = $productId }

        try {
            if ($PSBoundParameters.ContainsKey('Name')) {
                $setClauses.Add('Name = @Name'); $parameters.Name = $Name; $changes.Add("Name = '$Name'")
            }
            if ($PSBoundParameters.ContainsKey('Category')) {
                $categoryName = Resolve-PSBarCategory -Category $Category
                $setClauses.Add('Category = @Category'); $parameters.Category = $categoryName; $changes.Add("Category = '$categoryName'")
            }
            if ($PSBoundParameters.ContainsKey('Supplier')) {
                $supplierId = $null
                if (-not [string]::IsNullOrWhiteSpace($Supplier)) {
                    $supplierId = Resolve-PSBarSupplierId -Name $Supplier
                }
                $setClauses.Add('SupplierId = @SupplierId'); $parameters.SupplierId = (ConvertTo-PSBarDbValue -Value $supplierId); $changes.Add("Supplier = '$Supplier'")
            }
            if ($PSBoundParameters.ContainsKey('PackSize')) {
                $setClauses.Add('PackSize = @PackSize'); $parameters.PackSize = $PackSize; $changes.Add("PackSize = $PackSize")
            }
            if ($PSBoundParameters.ContainsKey('MinStock')) {
                $setClauses.Add('MinStock = @MinStock'); $parameters.MinStock = $MinStock; $changes.Add("MinStock = $MinStock")
            }
            if ($PSBoundParameters.ContainsKey('Active')) {
                $setClauses.Add('Active = @Active'); $parameters.Active = [int]$Active; $changes.Add("Active = $Active")
            }
        }
        catch {
            Write-Error -Message "Could not change product ${productId}: $($_.Exception.Message)" -Category InvalidArgument -TargetObject $productId
            return
        }

        if ($setClauses.Count -eq 0) {
            Write-Warning "Nothing to change for product $productId. Give at least one property, for example -MinStock 24."
            return
        }

        if (-not $PSCmdlet.ShouldProcess("product $productId", "Change $($changes -join ', ')")) {
            return
        }

        $setClauses.Add('UpdatedUtc = @UpdatedUtc')
        $parameters.UpdatedUtc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture)

        try {
            $changedRows = Invoke-PSBarQuery -As NonQuery -SqlParameters $parameters `
                -Query "UPDATE Product SET $($setClauses -join ', ') WHERE Id = @Id;"
        }
        catch {
            Write-Error -Message "Could not change product ${productId}: $($_.Exception.Message)" -Category WriteError -TargetObject $productId
            return
        }

        if ([int]$changedRows -eq 0) {
            Write-Error -Message "Product $productId does not exist." -Category ObjectNotFound -TargetObject $productId
            return
        }

        Write-PSBarLog -Message "Changed product ${productId}: $($changes -join ', ')." -Level Info
        if ($PassThru) {
            Get-PSBarProduct -Id $productId
        }
    }
}
