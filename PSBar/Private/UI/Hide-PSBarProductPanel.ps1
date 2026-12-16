function Hide-PSBarProductPanel {
    <#
    .SYNOPSIS
        Closes the side panel Nieuw product without adding anything.

    .DESCRIPTION
        Hides the panel, and enables the table and the button
        + Nieuw product again. What was typed is thrown away: the panel
        starts empty the next time (Show-PSBarProductPanel).

    .PARAMETER State
        The hashtable of the tab Voorraad, with ProductPanel.

    .EXAMPLE
        Hide-PSBarProductPanel -State $page.Tag
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [hashtable]$State
    )

    if ($null -ne $State['ProductPanel']) { $State.ProductPanel.Visible = $false }
    if ($null -ne $State['Grid']) { $State.Grid.Enabled = $true }
    if ($null -ne $State['NewProductButton']) { $State.NewProductButton.Enabled = $true }
}
