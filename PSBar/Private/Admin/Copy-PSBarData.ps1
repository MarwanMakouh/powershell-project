function Copy-PSBarData {
    <#
    .SYNOPSIS
        Returns a deep copy of a hashtable or array.

    .DESCRIPTION
        Hashtable.Clone() only copies the top level: nested hashtables and
        arrays would still be shared with the original. This function copies
        every level, so changing the copy never changes the original.

        Hashtables and arrays are copied recursively. Other values (strings,
        numbers, booleans) are returned as they are; they cannot be changed in
        place, so sharing them is safe.

    .PARAMETER InputObject
        The value to copy.

    .EXAMPLE
        $copy = Copy-PSBarData -InputObject $script:PSBarConfig

        Returns a copy of the cached configuration that the caller may change.
    #>
    [CmdletBinding()]
    [OutputType([hashtable], [object[]], [object])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [AllowEmptyCollection()]
        [object]$InputObject
    )

    if ($null -eq $InputObject) {
        return $null
    }

    if ($InputObject -is [System.Collections.IDictionary]) {
        $copy = @{}
        foreach ($key in $InputObject.Keys) {
            $copy[$key] = Copy-PSBarData -InputObject $InputObject[$key]
        }
        return $copy
    }

    if ($InputObject -is [array]) {
        $items = New-Object -TypeName 'System.Collections.Generic.List[object]'
        foreach ($item in $InputObject) {
            $items.Add((Copy-PSBarData -InputObject $item))
        }
        # The comma keeps PowerShell from unrolling the array into loose items.
        return , $items.ToArray()
    }

    return $InputObject
}
