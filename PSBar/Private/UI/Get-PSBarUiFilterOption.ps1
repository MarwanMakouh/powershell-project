function Get-PSBarUiFilterOption {
    <#
    .SYNOPSIS
        Returns the choices of a row of filter buttons: Alle, then every value once, sorted.

    .DESCRIPTION
        A pure function, with its own tests. For the filter buttons of the
        dashboard (New-PSBarUiSegment): the categories on Tellen, the
        locations on Voorraad. Empty values are left out, the comparison is
        case-insensitive (the first spelling is kept), and 'Alle' always
        comes first.

    .PARAMETER Value
        The values, for example the Category of every stock line.

    .EXAMPLE
        Get-PSBarUiFilterOption -Value 'Water', 'Bier', 'water', ''

        Returns 'Alle', 'Bier', 'Water'.

    .EXAMPLE
        Get-PSBarUiFilterOption -Value @()

        Returns only 'Alle'.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyCollection()]
        [AllowEmptyString()]
        [string[]]$Value
    )

    $seen = @{}
    $unique = New-Object -TypeName 'System.Collections.Generic.List[string]'
    foreach ($item in @($Value)) {
        if ([string]::IsNullOrWhiteSpace($item)) { continue }
        $key = $item.Trim().ToUpperInvariant()
        if ($seen.ContainsKey($key)) { continue }
        $seen[$key] = $true
        $unique.Add($item.Trim())
    }
    @('Alle') + @($unique | Sort-Object)
}
