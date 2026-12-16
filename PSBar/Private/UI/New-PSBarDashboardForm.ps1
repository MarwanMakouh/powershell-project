function New-PSBarDashboardForm {
    <#
    .SYNOPSIS
        Builds the dashboard window: the tabs and the status bar, without showing it.

    .DESCRIPTION
        Makes the window of Show-PSBarDashboard (version 1.5.0):

          - left, over the full height, a white side bar with the logo, a
            button per tab and the user (New-PSBarUiSidebar)
          - right of it, at the top, a white bar with the title of the
            visible tab (New-PSBarUiTopBar)
          - below that a TabControl that fills the rest, with one tab page
            per entry of -Tab, each built by its own private function (the
            Builder of Get-PSBarDashboardTab). Its own tabs are hidden: the
            buttons in the side bar take their place, because classic tabs
            cannot be made modern without drawing them yourself
          - a flat status bar at the bottom with the host and its HostRole,
            the user, the highest role, and the last action

        Every colour and the font come from Get-PSBarUiTheme.

        The Tag of the window is a hashtable with the label of the last action
        (LastAction), the HostRole and the roles. Event handlers run after the
        function that made them has returned, so they cannot rely on its
        variables; through the window they reach what they need.

        Building and showing are separate, so a test can build the window and
        look at its tabs without showing it.

    .PARAMETER Tab
        The tabs, as Get-PSBarDashboardTab returns them.

    .PARAMETER HostRole
        The HostRole of this host, for the status bar.

    .PARAMETER Role
        The roles of the user, for the status bar.

    .PARAMETER UserName
        The user, as DOMAIN\name. Default: the current user.

    .EXAMPLE
        $form = New-PSBarDashboardForm -Tab (Get-PSBarDashboardTab -HostRole Central -Role Manager) -HostRole Central -Role Teller, Manager
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Only creates a window in memory; nothing outside the process changes.')]
    [CmdletBinding()]
    [OutputType([System.Object])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [object[]]$Tab,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$HostRole,

        [AllowEmptyCollection()]
        [string[]]$Role = @(),

        [ValidateNotNullOrEmpty()]
        [string]$UserName = ('{0}\{1}' -f [Environment]::UserDomainName, [Environment]::UserName)
    )

    $highestRole = '(geen)'
    foreach ($candidate in 'Teller', 'Manager', 'Admin') {
        if ($Role -contains $candidate) { $highestRole = $candidate }
    }

    $form = New-Object -TypeName System.Windows.Forms.Form
    $form.Text          = "PSBar - $env:COMPUTERNAME"
    $form.Name          = 'PSBarDashboard'
    $form.ClientSize    = New-Object -TypeName System.Drawing.Size -ArgumentList 1100, 700
    $form.MinimumSize   = New-Object -TypeName System.Drawing.Size -ArgumentList 900, 560
    $form.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
    $form.Font          = New-Object -TypeName System.Drawing.Font -ArgumentList (Get-PSBarUiTheme).FontName, 10
    $form.BackColor     = Get-PSBarUiColor -Name Background
    $form.ForeColor     = Get-PSBarUiColor -Name Text

    # --- Status bar -------------------------------------------------------------------------
    # Flat: the System renderer draws the BackColor, without the gradient of
    # the default renderer, and no sizing grip in the corner.
    $statusBar = New-Object -TypeName System.Windows.Forms.StatusStrip
    $statusBar.Name       = 'StatusBar'
    $statusBar.RenderMode = [System.Windows.Forms.ToolStripRenderMode]::System
    $statusBar.SizingGrip = $false
    $statusBar.BackColor  = Get-PSBarUiColor -Name Surface
    $statusBar.ForeColor  = Get-PSBarUiColor -Name MutedText
    $labels = [ordered]@{
        HostName   = "Host: $env:COMPUTERNAME ($HostRole)"
        User       = "Gebruiker: $UserName"
        Role       = "Rol: $highestRole"
        LastAction = 'Laatste actie: -'
    }
    $labelControls = @{}
    foreach ($key in $labels.Keys) {
        $label = New-Object -TypeName System.Windows.Forms.ToolStripStatusLabel
        $label.Name        = "Status$key"
        $label.Text        = $labels[$key]
        $label.BorderSides = [System.Windows.Forms.ToolStripStatusLabelBorderSides]::Right
        $label.Padding     = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 6, 2, 6, 2
        $null = $statusBar.Items.Add($label)
        $labelControls[$key] = $label
    }
    # The last action takes the rest of the width.
    $labelControls['LastAction'].Spring      = $true
    $labelControls['LastAction'].TextAlign   = [System.Drawing.ContentAlignment]::MiddleLeft
    $labelControls['LastAction'].BorderSides = [System.Windows.Forms.ToolStripStatusLabelBorderSides]::None

    $form.Tag = @{
        LastAction = $labelControls['LastAction']
        HostRole   = $HostRole
        Role       = @($Role)
    }

    # --- Tabs -------------------------------------------------------------------------------
    # The tabs themselves are hidden (flat, 1 pixel high, no width): the
    # buttons in the side bar take their place. Ctrl+Tab still works.
    $tabControl = New-Object -TypeName System.Windows.Forms.TabControl
    $tabControl.Name       = 'Tabs'
    $tabControl.Dock       = [System.Windows.Forms.DockStyle]::Fill
    $tabControl.Appearance = [System.Windows.Forms.TabAppearance]::FlatButtons
    $tabControl.SizeMode   = [System.Windows.Forms.TabSizeMode]::Fixed
    $tabControl.ItemSize   = New-Object -TypeName System.Drawing.Size -ArgumentList 0, 1
    foreach ($definition in $Tab) {
        $page = & $definition.Builder -Form $form
        $tabControl.TabPages.Add($page)
    }
    $tabControl.SelectedIndex = 0

    $topBar  = New-PSBarUiTopBar
    $sidebar = New-PSBarUiSidebar -TabControl $tabControl -TopBar $topBar -HostRole $HostRole -RoleText $highestRole -UserName $UserName

    # Docking follows the reverse order of the controls: the control added
    # last docks first. So the status bar takes the bottom, the side bar the
    # left over the full height above it, the top bar the top of what is
    # left, and the tabs fill the rest.
    $form.Controls.Add($tabControl)
    $form.Controls.Add($topBar)
    $form.Controls.Add($sidebar)
    $form.Controls.Add($statusBar)

    # Once the window is on the screen, the first tab reads its data; the
    # others wait until they are clicked (Invoke-PSBarUiTabFirstShow).
    $form.Add_Shown({
            param ($window)
            Invoke-PSBarUiTabFirstShow -TabControl $window.Controls['Tabs']
        })

    Set-PSBarUiLastAction -Form $form -Text 'Dashboard geopend'
    $form
}
