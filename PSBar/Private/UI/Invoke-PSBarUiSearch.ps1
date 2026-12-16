function Invoke-PSBarUiSearch {
    <#
    .SYNOPSIS
        Filters the visible tab of the dashboard on what was typed in the search field.

    .DESCRIPTION
        The search field sits in the top bar (New-PSBarUiTopBar) and works
        on the tab that is visible. A tab that can be searched keeps in the
        Tag of its page (a hashtable):

          Search    the text it filters on; every tab remembers its own
          OnSearch  a script block that shows the data again, called with
                    the Tag as its only argument

        This stores the text and runs OnSearch. A tab without OnSearch
        (Status) is left alone; the field is hidden there
        (Update-PSBarUiNavigation). Whether a row matches is decided by the
        pure function Test-PSBarUiSearchMatch.

    .PARAMETER TabControl
        The TabControl of the dashboard.

    .PARAMETER Text
        What the user typed.

    .EXAMPLE
        Invoke-PSBarUiSearch -TabControl $form.Controls['Tabs'] -Text 'cola'
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$TabControl,

        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Text
    )

    $page = $TabControl.SelectedTab
    if (($null -eq $page) -or -not ($page.Tag -is [hashtable]) -or ($null -eq $page.Tag['OnSearch'])) { return }
    $page.Tag['Search'] = $Text
    & $page.Tag['OnSearch'] $page.Tag
}
