function ConvertFrom-PSBarCountGrid {
    <#
    .SYNOPSIS
        Turns the filled-in rows of the tab Tellen into input for New-PSBarStockCount.

    .DESCRIPTION
        A pure function: it reads only its input and changes nothing, so the
        rules have their own unit tests without a window. The tab Tellen
        calls it for every cell while the user types (to colour a wrong
        cell) and for all rows when the user clicks Opslaan.

        Per row, the text of the column Nieuwe telling:

          - empty, or only spaces: skipped, the product is not counted
          - spaces around the number are ignored: ' 12 ' is 12
          - only the digits 0-9: a whole number of 0 or more, at most
            2147483647
          - anything else is refused, with a reason a bar employee
            understands: a negative number, a number with a comma or a
            point, or no number at all

        Returns one object with:

          Valid    one object per accepted row with ProductName and Quantity
                   ([int]): pipe them to New-PSBarStockCount
          Invalid  one object per refused row with ProductName, Text and
                   Reason

    .PARAMETER Row
        The rows of the grid: objects with ProductName and Text (the text in
        the column Nieuwe telling; $null counts as empty).

    .EXAMPLE
        $converted = ConvertFrom-PSBarCountGrid -Row @([PSCustomObject]@{ ProductName = 'Cola'; Text = '12' })
        $converted.Valid | New-PSBarStockCount

        Saves a count of 12 Cola.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [AllowNull()]
        [object[]]$Row
    )

    $valid   = New-Object -TypeName 'System.Collections.Generic.List[object]'
    $invalid = New-Object -TypeName 'System.Collections.Generic.List[object]'

    foreach ($item in @($Row)) {
        if ($null -eq $item) { continue }
        $name = [string]$item.ProductName
        $text = [string]$item.Text
        $trimmed = $text.Trim()
        if ($trimmed -eq '') { continue }

        $reason = $null
        $quantity = 0
        if ($trimmed -match '^[0-9]+$') {
            if (-not [int]::TryParse($trimmed, [Globalization.NumberStyles]::None, [Globalization.CultureInfo]::InvariantCulture, [ref]$quantity)) {
                $reason = 'Dit getal is te groot.'
            }
        }
        elseif ($trimmed -match '^-\s*[0-9]') {
            $reason = 'Een aantal kan niet negatief zijn: vul 0 of meer in.'
        }
        elseif ($trimmed -match '^[0-9]*[.,][0-9]+$') {
            $reason = 'Alleen hele aantallen: geen komma of punt.'
        }
        else {
            $reason = 'Dit is geen getal: vul een heel aantal van 0 of meer in.'
        }

        if ($null -eq $reason) {
            $valid.Add([PSCustomObject]@{ ProductName = $name; Quantity = $quantity })
        }
        else {
            $invalid.Add([PSCustomObject]@{ ProductName = $name; Text = $text; Reason = $reason })
        }
    }

    [PSCustomObject]@{
        Valid   = $valid.ToArray()
        Invalid = $invalid.ToArray()
    }
}
