function New-PSBarDashboardForm {
    <#
    .SYNOPSIS
        Builds the dashboard window: the tabs and the status bar, without showing it.

    .DESCRIPTION
        Makes the window of Show-PSBarDashboard:

          - a TabControl that fills the window, with one tab page per entry of
            -Tab, each built by its own private function (the Builder of
            Get-PSBarDashboardTab)
          - a status bar at the bottom with the host and its HostRole, the
            user, the highest role, and the last action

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
    $form.ClientSize    = New-Object -TypeName System.Drawing.Size -ArgumentList 900, 560
    $form.MinimumSize   = New-Object -TypeName System.Drawing.Size -ArgumentList 640, 420
    $form.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen

    # --- Status bar -------------------------------------------------------------------------
    $statusBar = New-Object -TypeName System.Windows.Forms.StatusStrip
    $statusBar.Name = 'StatusBar'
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
    $tabControl = New-Object -TypeName System.Windows.Forms.TabControl
    $tabControl.Name = 'Tabs'
    $tabControl.Dock = [System.Windows.Forms.DockStyle]::Fill
    foreach ($definition in $Tab) {
        $page = & $definition.Builder -Form $form
        $tabControl.TabPages.Add($page)
    }

    # Docking follows the reverse order of the controls: the status bar
    # (added last) takes the bottom first, the tabs fill what is left.
    $form.Controls.Add($tabControl)
    $form.Controls.Add($statusBar)
    $tabControl.BringToFront()

    Set-PSBarUiLastAction -Form $form -Text 'Dashboard geopend'
    $form
}
