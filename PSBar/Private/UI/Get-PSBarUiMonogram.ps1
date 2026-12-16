function Get-PSBarUiMonogram {
    <#
    .SYNOPSIS
        Returns the monogram (two initials) for the circle of the user in the side bar of the dashboard.

    .DESCRIPTION
        A pure function, with its own tests. The domain is left out
        (BAR\test.teller becomes test.teller), then the name is split on a
        dot, a hyphen, an underscore or a space:

          two or more parts   the first letter of the first two parts
                              (test.teller -> TT, jan-de.smet -> JD)
          one part            its first two letters (Administrator -> AD)
          nothing usable      '?'

        Always in capitals.

    .PARAMETER UserName
        The user, as DOMAIN\name or as name.

    .EXAMPLE
        Get-PSBarUiMonogram -UserName 'BAR\test.teller'

        Returns 'TT'.

    .EXAMPLE
        Get-PSBarUiMonogram -UserName 'BAR\Administrator'

        Returns 'AD'.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$UserName
    )

    $name = $UserName
    $slash = $name.LastIndexOf('\')
    if ($slash -ge 0) { $name = $name.Substring($slash + 1) }
    $parts = @($name -split '[.\-_ ]' | Where-Object { $_ -match '^[A-Za-z0-9]' })

    if ($parts.Count -ge 2) { return ($parts[0].Substring(0, 1) + $parts[1].Substring(0, 1)).ToUpperInvariant() }
    if ($parts.Count -eq 1) {
        $length = [Math]::Min(2, $parts[0].Length)
        return $parts[0].Substring(0, $length).ToUpperInvariant()
    }
    '?'
}
