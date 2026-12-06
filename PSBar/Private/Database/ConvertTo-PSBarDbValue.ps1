function ConvertTo-PSBarDbValue {
    <#
    .SYNOPSIS
        Converts an empty value to a database NULL for a query parameter.

    .DESCRIPTION
        $null and empty strings become [DBNull]::Value, so SQLite stores NULL.
        Every other value is returned as it is.

    .PARAMETER Value
        The value for a SQL parameter.

    .EXAMPLE
        @{ Email = (ConvertTo-PSBarDbValue -Value $Email) }

        Stores NULL when no e-mail address was given.
    #>
    [CmdletBinding()]
    [OutputType([object], [DBNull])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [object]$Value
    )

    if (($null -eq $Value) -or (($Value -is [string]) -and ($Value.Length -eq 0))) {
        return [DBNull]::Value
    }
    return $Value
}
