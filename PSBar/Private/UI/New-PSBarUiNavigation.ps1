function New-PSBarUiNavigation {
    <#
    .SYNOPSIS
        Makes the row of flat buttons that replaces the tabs of the TabControl.

    .DESCRIPTION
        The classic tabs of a TabControl cannot be given a flat, modern look
        without drawing them yourself. So New-PSBarDashboardForm hides them,
        and this row of buttons, one per tab page, takes their place:

          - a button per tab page, with the title of the page
          - a click shows that page (SelectedTab)
          - the button of the visible page is blue (Update-PSBarUiNavigation),
            the others are grey like the background

        The TabControl itself stays: it still holds the pages, and
        Ctrl+Tab still switches between them. Its SelectedIndexChanged event
        updates the buttons, so the buttons are right whichever way the page
        changed.

        Each button finds the TabControl and its page through its Tag; the
        TabControl finds the row through its own Tag.

    .PARAMETER TabControl
        The TabControl with the tab pages already added.

    .EXAMPLE
        $navigation = New-PSBarUiNavigation -TabControl $tabControl
        $form.Controls.Add($navigation)
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Only creates controls in memory; nothing outside the process changes.')]
    [CmdletBinding()]
    [OutputType([System.Object])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$TabControl
    )

    $font = New-Object -TypeName System.Drawing.Font -ArgumentList (Get-PSBarUiTheme).FontName, 12

    $navigation = New-Object -TypeName System.Windows.Forms.FlowLayoutPanel
    $navigation.Name         = 'Navigation'
    $navigation.Dock         = [System.Windows.Forms.DockStyle]::Top
    $navigation.AutoSize     = $true
    $navigation.WrapContents = $true
    $navigation.Padding      = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 12, 10, 12, 10
    $navigation.BackColor    = Get-PSBarUiColor -Name Background

    foreach ($page in $TabControl.TabPages) {
        $button = New-Object -TypeName System.Windows.Forms.Button
        $button.Name        = "Nav$($page.Name)"
        $button.Text        = $page.Text
        $button.Font        = $font
        $button.AutoSize    = $true
        $button.MinimumSize = New-Object -TypeName System.Drawing.Size -ArgumentList 130, 40
        $button.Margin      = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 0, 0, 8, 0
        $button.FlatStyle   = [System.Windows.Forms.FlatStyle]::Flat
        $button.FlatAppearance.BorderSize = 0
        $button.Cursor      = [System.Windows.Forms.Cursors]::Hand
        $button.UseVisualStyleBackColor = $false
        $button.Tag         = @{ TabControl = $TabControl; Page = $page }
        $button.Add_Click({
                param ($source)
                $source.Tag.TabControl.SelectedTab = $source.Tag.Page
                Update-PSBarUiNavigation -TabControl $source.Tag.TabControl
            })
        $navigation.Controls.Add($button)
    }

    $TabControl.Tag = @{ Navigation = $navigation }
    $TabControl.Add_SelectedIndexChanged({
            param ($source)
            Update-PSBarUiNavigation -TabControl $source
        })
    Update-PSBarUiNavigation -TabControl $TabControl
    $navigation
}
