function New-PSBarProduct {
    <#
    .SYNOPSIS
        Creates a new product in the central catalog.

    .DESCRIPTION
        Adds an active product to the Product table and returns it as a
        PSBar.Product object.

        Every parameter can come from the pipeline by property name, so a CSV
        file with the columns Name, Category, Supplier, PackSize and MinStock
        can be imported with Import-Csv products.csv | New-PSBarProduct. A
        row that fails gives an error for that row; the other rows are still
        created.

        Only on the central host, and only for the role Manager.

    .PARAMETER Name
        Product name, 2 to 60 characters. Must be unique.

    .PARAMETER Category
        One of the Categories from the configuration. Tab completion shows
        them; the check is case-insensitive.

    .PARAMETER Supplier
        Name of an existing supplier. Optional.

    .PARAMETER PackSize
        Number of units per package that is ordered, 1 to 100. Default: 1.

    .PARAMETER MinStock
        Minimum stock before ordering, 0 to 1000. Default: 0.

    .EXAMPLE
        New-PSBarProduct -Name 'Leffe Blond 33cl' -Category Bier -Supplier 'Brouwerij Het Anker' -PackSize 24 -MinStock 48

        Creates one product.

    .EXAMPLE
        Import-Csv .\products.csv | New-PSBarProduct -WhatIf

        Shows which products from the CSV file would be created.

    .NOTES
        Role:     Manager.
        Runs on:  The central host.
        Changes:  Adds a Product row to the central database.

        The product reaches the bar locations with the next Sync-
        PSBarData.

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
        [ValidateLength(2, 60)]
        [string]$Name,

        [Parameter(Mandatory = $true, ValueFromPipelineByPropertyName = $true)]
        [ValidateScript({ $null = Resolve-PSBarCategory -Category $_; $true })]
        [ArgumentCompleter({
                param ($commandName, $parameterName, $wordToComplete, $commandAst, $fakeBoundParameters)
                Complete-PSBarCategory -WordToComplete $wordToComplete
            })]
        [string]$Category,

        [Parameter(ValueFromPipelineByPropertyName = $true)]
        [AllowEmptyString()]
        [string]$Supplier,

        [Parameter(ValueFromPipelineByPropertyName = $true)]
        [ValidateRange(1, 100)]
        [int]$PackSize = 1,

        [Parameter(ValueFromPipelineByPropertyName = $true)]
        [ValidateRange(0, 1000)]
        [int]$MinStock = 0
    )

    begin {
        Assert-PSBarHostRole -HostRole Central -Reason 'The catalog is managed centrally.'
        Assert-PSBarPermission -Role Manager
    }

    process {
        if (-not $PSCmdlet.ShouldProcess($Name, 'Create product')) {
            return
        }

        try {
            $categoryName = Resolve-PSBarCategory -Category $Category
            $supplierId   = $null
            if (-not [string]::IsNullOrWhiteSpace($Supplier)) {
                $supplierId = Resolve-PSBarSupplierId -Name $Supplier
            }

            $productId = [guid]::NewGuid().ToString()
            $null = Invoke-PSBarQuery -As NonQuery `
                -Query @'
INSERT INTO Product (Id, Name, Category, SupplierId, PackSize, MinStock, Active, UpdatedUtc)
VALUES (@Id, @Name, @Category, @SupplierId, @PackSize, @MinStock, 1, @UpdatedUtc);
'@ `
                -SqlParameters @{
                    Id         = $productId
                    Name       = $Name
                    Category   = $categoryName
                    SupplierId = (ConvertTo-PSBarDbValue -Value $supplierId)
                    PackSize   = $PackSize
                    MinStock   = $MinStock
                    UpdatedUtc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture)
                }
        }
        catch {
            # One failing row must not stop the rest of the pipeline.
            Write-Error -Message "Could not create product '$Name': $($_.Exception.Message)" -Category WriteError -TargetObject $Name
            return
        }

        Write-PSBarLog -Message "Created product '$Name' ($productId)." -Level Info
        Get-PSBarProduct -Id $productId
    }
}
