function Set-PSBarUiChoice {
    <#
    .SYNOPSIS
        Fills a drop-down list with 'Alle' and the given values, keeping the current choice.

    .DESCRIPTION
        Used by the tabs Voorraad and Bestellen for the lists of locations
        and suppliers. The first item is always 'Alle' (no filter), then the
        unique values in alphabetical order. When the item that was selected
        still exists, it stays selected; otherwise 'Alle' is selected.

        Sets $State.Filling while it works, so the SelectedIndexChanged
        handler of the list can skip the changes made here.

    .PARAMETER ComboBox
        The drop-down list.

    .PARAMETER Value
        The values, for example the locations of the lines. Duplicates and
        empty values are left out.

    .PARAMETER State
        The hashtable of the tab, with the key Filling.

    .EXAMPLE
        Set-PSBarUiChoice -ComboBox $state.LocationBox -Value ($lines.Location) -State $state
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Only changes the items of a list in the window; nothing outside the process changes.')]
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$ComboBox,

        [AllowEmptyCollection()]
        [AllowNull()]
        [string[]]$Value,

        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [hashtable]$State
    )

    $current = [string]$ComboBox.SelectedItem
    $items = @('Alle') + @($Value | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Sort-Object -Unique)
    $State.Filling = $true
    try {
        $ComboBox.Items.Clear()
        $ComboBox.Items.AddRange([object[]]$items)
        $index = [array]::IndexOf($items, $current)
        if ($index -lt 0) { $index = 0 }
        $ComboBox.SelectedIndex = $index
    }
    finally {
        $State.Filling = $false
    }
}
