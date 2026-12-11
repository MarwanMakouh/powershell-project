function Get-PSBarConfigurationHash {
    <#
    .SYNOPSIS
        Returns the SHA256 hash of the content of a PSBar configuration file.

    .DESCRIPTION
        A pure calculation: the same text always gives the same hash.

        Only the content counts, not the layout around it. Before hashing:
          - a byte order mark at the start is removed
          - every line loses the spaces at its end
          - empty lines are left out
          - comment lines (starting with #) are left out: Install-PSBar writes
            the time of writing in a comment, and that must not count as a
            difference
          - the lines are joined with a line feed, so CRLF and LF give the
            same hash

        The Get of the resource Configuration does exactly the same on the
        bar location, inside its scriptblock, because the PSBar module may be
        missing or outdated there. The unit tests check that both give the
        same hash.

        Returns the hash as 64 hexadecimal characters in capitals, like
        Get-FileHash.

    .PARAMETER Text
        The text of the configuration file.

    .EXAMPLE
        Get-PSBarConfigurationHash -Text (ConvertTo-PSBarEndpointConfigText -Config $endpointConfig)

        Returns the hash of the configuration of one bar location.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Text
    )

    $content = @(foreach ($line in ($Text.TrimStart([char]0xFEFF) -split "`r?`n")) {
            $trimmed = $line.TrimEnd()
            if ($trimmed.Trim().Length -eq 0) { continue }
            if ($trimmed.TrimStart().StartsWith('#')) { continue }
            $trimmed
        }) -join "`n"

    $sha256 = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = $sha256.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($content))
    }
    finally {
        $sha256.Dispose()
    }
    ([BitConverter]::ToString($bytes)) -replace '-', ''
}
