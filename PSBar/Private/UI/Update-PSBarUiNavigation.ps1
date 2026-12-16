function Update-PSBarUiNavigation {
    <#
    .SYNOPSIS
        Marks the button of the visible tab page in the side bar, and shows its title in the top bar.

    .DESCRIPTION
        Goes over the buttons of the navigation (New-PSBarUiNavigation),
        which the TabControl keeps in its Tag:

          the visible page   light indigo (NavActive) with dark indigo, bold
                             letters (NavActiveText), and an indigo square
                             with a white letter
          the other pages    white with dark letters, a light grey square,
                             and a light grey under the mouse

        Then the top bar (New-PSBarUiTopBar), when there is one, gets the
        title of the visible page (its Text) and its subtitle (its
        AccessibleDescription, set by New-PSBarUiTabPage).

        Then the visible tab loads its data if it is the first time it is
        shown (Invoke-PSBarUiTabFirstShow).

        Called after a click on a navigation button and by the
        SelectedIndexChanged event of the TabControl.

    .PARAMETER TabControl
        The TabControl of the dashboard, with the navigation in its Tag.

    .EXAMPLE
        Update-PSBarUiNavigation -TabControl $form.Controls['Tabs']
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Only changes the look of controls in the window; nothing outside the process changes.')]
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$TabControl
    )

    if (-not ($TabControl.Tag -is [hashtable]) -or ($null -eq $TabControl.Tag['Navigation'])) { return }

    $selected = $TabControl.SelectedTab
    foreach ($button in $TabControl.Tag['Navigation'].Controls) {
        if (-not ($button.Tag -is [hashtable])) { continue }
        $isActive = ($button.Tag['Page'] -eq $selected)
        $style = [System.Drawing.FontStyle]::Regular
        if ($isActive) {
            $style = [System.Drawing.FontStyle]::Bold
            $button.BackColor = Get-PSBarUiColor -Name NavActive
            $button.ForeColor = Get-PSBarUiColor -Name NavActiveText
            $button.FlatAppearance.MouseOverBackColor = Get-PSBarUiColor -Name NavActive
            $button.FlatAppearance.MouseDownBackColor = Get-PSBarUiColor -Name NavActive
            $button.Tag['SquareBack'] = Get-PSBarUiColor -Name Accent
            $button.Tag['SquareFore'] = Get-PSBarUiColor -Name AccentText
        }
        else {
            $button.BackColor = Get-PSBarUiColor -Name Surface
            $button.ForeColor = Get-PSBarUiColor -Name Text
            $button.FlatAppearance.MouseOverBackColor = Get-PSBarUiColor -Name SecondaryHover
            $button.FlatAppearance.MouseDownBackColor = Get-PSBarUiColor -Name SecondaryPressed
            $button.Tag['SquareBack'] = Get-PSBarUiColor -Name Initial
            $button.Tag['SquareFore'] = Get-PSBarUiColor -Name InitialText
        }
        if ($button.Font.Style -ne $style) {
            $button.Font = New-Object -TypeName System.Drawing.Font -ArgumentList $button.Font.FontFamily, $button.Font.Size, $style
        }
        $button.Invalidate()
    }

    $topBar = $TabControl.Tag['TopBar']
    if (($null -ne $topBar) -and ($null -ne $selected)) {
        $topBar.Controls.Find('TopBarTitle', $true)[0].Text    = $selected.Text
        $topBar.Controls.Find('TopBarSubtitle', $true)[0].Text = [string]$selected.AccessibleDescription
        # The search field: only on a tab that can be searched, with the
        # text that tab remembers. Filled by code, so it is no new search.
        $search = @($topBar.Controls.Find('TopBarSearch', $true)) | Select-Object -First 1
        if ($null -ne $search) {
            $canSearch = ($selected.Tag -is [hashtable]) -and ($null -ne $selected.Tag['OnSearch'])
            $search.Visible = $canSearch
            $topBar.Tag['Filling'] = $true
            try {
                $search.Text = ''
                if ($canSearch) { $search.Text = [string]$selected.Tag['Search'] }
            }
            finally {
                $topBar.Tag['Filling'] = $false
            }
        }
    }

    # A tab reads its data the first time it is visible (version 1.5.0).
    Invoke-PSBarUiTabFirstShow -TabControl $TabControl
}
