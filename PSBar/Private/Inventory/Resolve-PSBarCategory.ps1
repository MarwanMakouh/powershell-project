function Resolve-PSBarCategory {
    <#
    .SYNOPSIS
        Checks a category against the configuration and returns its exact name.

    .DESCRIPTION
        Categories are compared case-insensitively, but stored with the
        spelling from the configuration: 'bier' is stored as 'Bier'. Throws an
        error that lists the valid categories when the category is unknown.

        Used in the ValidateScript of every -Category parameter and again in
        the function body to get the exact spelling.

    .PARAMETER Category
        The category to check.

    .EXAMPLE
        Resolve-PSBarCategory -Category 'bier'

        Returns 'Bier'.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Category
    )

    $categories = @((Get-PSBarConfig -ErrorAction Stop).Categories)
    $match = @($categories | Where-Object { $_ -ieq $Category })
    if ($match.Count -eq 0) {
        throw "Category '$Category' is not in Categories in the configuration. Valid categories: $($categories -join ', ')."
    }
    return $match[0]
}
