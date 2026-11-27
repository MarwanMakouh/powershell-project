function ConvertTo-PSBarPsd1 {
    <#
    .SYNOPSIS
        Converts a value to PowerShell data file (.psd1) syntax.

    .DESCRIPTION
        PowerShell can read a .psd1 file (Import-PowerShellDataFile) but has no
        built-in way to write one. This function writes a value as .psd1 text
        that Import-PowerShellDataFile can read back:

        - $null and booleans    as $null, $true, $false
        - strings               in single quotes; single quotes are doubled
        - numbers               with a dot as decimal separator, always
        - arrays                as @( ... ), one item per line
        - hashtables            as @{ ... }, one key per line, '=' aligned

        Arrays and hashtables are written recursively, every level indented
        four spaces more. Ordered hashtables keep their order; normal
        hashtables are sorted by key, so the output is always the same for the
        same data. Any other type (for example a DateTime) gives an error.

    .PARAMETER InputObject
        The value to convert, usually a (nested) hashtable.

    .PARAMETER IndentLevel
        Indentation level of the value. Used by the recursive calls; leave it
        at 0.

    .EXAMPLE
        ConvertTo-PSBarPsd1 -InputObject @{ LogLevel = 'Info'; Owner = "Bart's bar" }

        Returns:
        @{
            LogLevel = 'Info'
            Owner    = 'Bart''s bar'
        }
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [AllowEmptyCollection()]
        [object]$InputObject,

        [ValidateRange(0, 100)]
        [int]$IndentLevel = 0
    )

    $newLine   = [Environment]::NewLine
    $indent    = '    ' * $IndentLevel
    $inner     = '    ' * ($IndentLevel + 1)
    $invariant = [Globalization.CultureInfo]::InvariantCulture

    # --- $null and booleans ---------------------------------------------------------
    # Booleans before numbers: they must never be written as 0/1.
    if ($null -eq $InputObject) {
        return '$null'
    }
    if ($InputObject -is [bool]) {
        if ($InputObject) { return '$true' } else { return '$false' }
    }

    # --- Strings --------------------------------------------------------------------
    # Inside single quotes only a single quote has a special meaning; it is
    # escaped by doubling it. PowerShell also treats the typographic quotes
    # U+2018, U+2019, U+201A and U+201B as single quotes, so those are doubled
    # too. $ and ` stay literal in single quotes, so nothing else is needed.
    if (($InputObject -is [string]) -or ($InputObject -is [char])) {
        $escaped = ([string]$InputObject) -replace '([''\u2018\u2019\u201A\u201B])', '$1$1'
        return "'$escaped'"
    }

    # --- Numbers --------------------------------------------------------------------
    # InvariantCulture: with Belgian regional settings 1.5 would otherwise be
    # written as 1,5, which PowerShell reads as an array of 1 and 5.
    if (($InputObject -is [int]) -or ($InputObject -is [long]) -or
        ($InputObject -is [byte]) -or ($InputObject -is [int16])) {
        return $InputObject.ToString($invariant)
    }
    if (($InputObject -is [double]) -or ($InputObject -is [single])) {
        # 'R' (round-trip) keeps every digit, so the value reads back the same.
        return $InputObject.ToString('R', $invariant)
    }
    if ($InputObject -is [decimal]) {
        # Without the d suffix PowerShell would read the number back as a double.
        return $InputObject.ToString($invariant) + 'd'
    }

    # --- Hashtables -----------------------------------------------------------------
    if ($InputObject -is [System.Collections.IDictionary]) {
        if ($InputObject.Count -eq 0) {
            return '@{}'
        }

        if ($InputObject -is [System.Collections.Specialized.OrderedDictionary]) {
            $keys = @($InputObject.Keys)
        }
        else {
            $keys = @($InputObject.Keys | Sort-Object)
        }

        # A key that is a plain name can stay unquoted, any other key is quoted.
        $keyTexts = @{}
        foreach ($key in $keys) {
            if (-not ($key -is [string])) {
                throw "ConvertTo-PSBarPsd1: hashtable key '$key' of type $($key.GetType().Name) is not supported; only string keys are."
            }
            if ($key -match '^[A-Za-z_][A-Za-z0-9_]*$') {
                $keyTexts[$key] = $key
            }
            else {
                $keyTexts[$key] = ConvertTo-PSBarPsd1 -InputObject $key
            }
        }
        $width = ($keyTexts.Values | Measure-Object -Property Length -Maximum).Maximum

        $lines = foreach ($key in $keys) {
            $value = ConvertTo-PSBarPsd1 -InputObject $InputObject[$key] -IndentLevel ($IndentLevel + 1)
            $inner + $keyTexts[$key].PadRight($width) + ' = ' + $value
        }
        return '@{' + $newLine + ($lines -join $newLine) + $newLine + $indent + '}'
    }

    # --- Arrays ---------------------------------------------------------------------
    if ($InputObject -is [array]) {
        if ($InputObject.Count -eq 0) {
            return '@()'
        }
        # Items separated by commas, so the result is one array expression.
        $items = foreach ($item in $InputObject) {
            $inner + (ConvertTo-PSBarPsd1 -InputObject $item -IndentLevel ($IndentLevel + 1))
        }
        return '@(' + $newLine + ($items -join (',' + $newLine)) + $newLine + $indent + ')'
    }

    throw "ConvertTo-PSBarPsd1: values of type $($InputObject.GetType().FullName) are not supported."
}
