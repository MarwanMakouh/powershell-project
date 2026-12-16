function Test-PSBarUiSearchMatch {
    <#
    .SYNOPSIS
        Tells whether a text matches what the user typed in the search field of the dashboard.

    .DESCRIPTION
        A pure function, with its own tests. The search text is trimmed and
        compared case-insensitively as a part of the text: 'cola' matches
        'Coca-Cola Zero'. An empty search matches everything, so clearing
        the field shows every row again.

    .PARAMETER Text
        The text of a row, for example the product name.

    .PARAMETER Search
        What the user typed.

    .EXAMPLE
        Test-PSBarUiSearchMatch -Text 'Coca-Cola Zero' -Search 'cola'

        Returns $true.

    .EXAMPLE
        Test-PSBarUiSearchMatch -Text 'Spa Blauw' -Search ''

        Returns $true: an empty search matches everything.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [AllowNull()]
        [string]$Text,

        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [AllowNull()]
        [string]$Search
    )

    $wanted = ([string]$Search).Trim()
    if ($wanted -eq '') { return $true }
    ([string]$Text).IndexOf($wanted, [StringComparison]::OrdinalIgnoreCase) -ge 0
}
