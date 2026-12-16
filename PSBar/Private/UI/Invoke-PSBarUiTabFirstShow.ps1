function Invoke-PSBarUiTabFirstShow {
    <#
    .SYNOPSIS
        Loads the data of the visible tab of the dashboard, the first time it becomes visible.

    .DESCRIPTION
        Before version 1.5.0 every tab read its data as soon as the window
        opened, also the tabs nobody looked at: on the central host the
        order proposal and the status of every host, which take a while.
        Now a tab reads its data only when it is shown for the first time.

        Each tab page keeps in its Tag (a hashtable):

          OnFirstShow  a script block that loads the data, called with the
                       Tag as its only argument
          FirstShown   set to $true here, so it runs only once

        Called by the Shown event of the window (the first tab) and by
        Update-PSBarUiNavigation when another tab becomes visible. Nothing
        happens before the window is visible: building the window must not
        start any reading.

    .PARAMETER TabControl
        The TabControl of the dashboard.

    .EXAMPLE
        Invoke-PSBarUiTabFirstShow -TabControl $form.Controls['Tabs']
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$TabControl
    )

    $window = $TabControl.FindForm()
    if (($null -eq $window) -or -not $window.Visible) { return }
    $page = $TabControl.SelectedTab
    if (($null -eq $page) -or -not ($page.Tag -is [hashtable])) { return }
    $tag = $page.Tag
    if ($tag['FirstShown'] -or ($null -eq $tag['OnFirstShow'])) { return }

    $tag['FirstShown'] = $true
    Write-Verbose "First time on the tab $($page.Name): loading its data."
    & $tag['OnFirstShow'] $tag
}
