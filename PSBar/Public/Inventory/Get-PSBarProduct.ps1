function Get-PSBarProduct {
    <#
    .SYNOPSIS
        Returns products from the PSBar catalog.

    .DESCRIPTION
        Returns PSBar.Product objects, sorted by name. By default only active
        products; use -IncludeInactive to also see products that are no
        longer used. A product asked for by -Id is always returned, active or
        not.

        Filters can be combined. Name and Supplier accept wildcards; all
        filters are case-insensitive.

        Works on the central host and on an endpoint. Needs the role Teller.

    .PARAMETER Name
        Product name or wildcard pattern. Default: all.

    .PARAMETER Id
        The Id (GUID) of one product. Also accepted from the pipeline.

    .PARAMETER Category
        Only products of this category. Tab completion shows the categories
        from the configuration.

    .PARAMETER Supplier
        Only products of this supplier (name or wildcard pattern).

    .PARAMETER IncludeInactive
        Also return inactive products.

    .EXAMPLE
        Get-PSBarProduct -Category Bier

        Returns all active beers.

    .EXAMPLE
        Get-PSBarProduct -Name '*cola*' -IncludeInactive

        Returns every product with 'cola' in the name, also inactive ones.

    .NOTES
        Role:     Teller.
        Runs on:  The central host or a bar location.
        Changes:  Nothing, it only reads.

        On a bar location the products come from the last catalog import,
        so a new product appears there after the next Sync-PSBarData.

    .LINK
        about_PSBar
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'commandName', Justification = 'PowerShell passes these five arguments to every ArgumentCompleter script block; the completer only needs wordToComplete.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'parameterName', Justification = 'PowerShell passes these five arguments to every ArgumentCompleter script block; the completer only needs wordToComplete.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'commandAst', Justification = 'PowerShell passes these five arguments to every ArgumentCompleter script block; the completer only needs wordToComplete.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'fakeBoundParameters', Justification = 'PowerShell passes these five arguments to every ArgumentCompleter script block; the completer only needs wordToComplete.')]
    [CmdletBinding(DefaultParameterSetName = 'Filter')]
    [OutputType('PSBar.Product')]
    param (
        [Parameter(ParameterSetName = 'Filter', Position = 0)]
        [ValidateNotNullOrEmpty()]
        [SupportsWildcards()]
        [string]$Name = '*',

        [Parameter(ParameterSetName = 'Id', Mandatory = $true, ValueFromPipelineByPropertyName = $true)]
        [guid]$Id,

        [Parameter(ParameterSetName = 'Filter')]
        [ValidateNotNullOrEmpty()]
        [ArgumentCompleter({
                param ($commandName, $parameterName, $wordToComplete, $commandAst, $fakeBoundParameters)
                Complete-PSBarCategory -WordToComplete $wordToComplete
            })]
        [string]$Category,

        [Parameter(ParameterSetName = 'Filter')]
        [ValidateNotNullOrEmpty()]
        [SupportsWildcards()]
        [string]$Supplier,

        [Parameter(ParameterSetName = 'Filter')]
        [switch]$IncludeInactive
    )

    begin {
        Assert-PSBarPermission -Role Teller
    }

    process {
        $query = @'
SELECT p.Id, p.Name, p.Category, p.SupplierId, s.Name AS SupplierName,
       p.PackSize, p.MinStock, p.Active, p.UpdatedUtc
FROM Product p
LEFT JOIN Supplier s ON s.Id = p.SupplierId
'@
        $parameters = @{}
        if ($PSCmdlet.ParameterSetName -eq 'Id') {
            $query += ' WHERE p.Id = @Id'
            $parameters.Id = $Id.ToString()
        }
        $query += ' ORDER BY p.Name;'

        $products = @(Invoke-PSBarQuery -Query $query -SqlParameters $parameters | ConvertTo-PSBarProduct)

        if ($PSCmdlet.ParameterSetName -eq 'Filter') {
            $products = @($products | Where-Object { $_.Name -like $Name })
            if (-not $IncludeInactive) {
                $products = @($products | Where-Object { $_.Active })
            }
            if ($PSBoundParameters.ContainsKey('Category')) {
                $products = @($products | Where-Object { $_.Category -ieq $Category })
            }
            if ($PSBoundParameters.ContainsKey('Supplier')) {
                $products = @($products | Where-Object { $_.Supplier -like $Supplier })
            }
        }

        # One object at a time: the type is PSBar.Product, not an array.
        foreach ($product in $products) { $product }
    }
}
