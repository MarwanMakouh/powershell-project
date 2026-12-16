function New-PSBarUiSidebar {
    <#
    .SYNOPSIS
        Makes the white side bar of the dashboard: the logo, the tabs and the user.

    .DESCRIPTION
        A white panel of 200 pixels wide, docked left over the full height
        above the status bar, with a thin grey line on the right (drawn in
        the Paint event). From top to bottom:

          SidebarLogo   an indigo square with a P, 'PSBar', and below it
                        what this window is for: 'Tellen en voorraad' on a
                        bar location, 'Beheer' on the central host
          SidebarMenu   the word MENU in small grey capitals
          Navigation    a button per tab (New-PSBarUiNavigation)
          SidebarUser   a dark circle with the initials of the user
                        (Get-PSBarUiMonogram), the user, and below it the
                        role and the host

    .PARAMETER TabControl
        The TabControl with the tab pages already added.

    .PARAMETER TopBar
        The top bar that shows the title of the visible tab.

    .PARAMETER HostRole
        The HostRole of this host: Endpoint or Central.

    .PARAMETER RoleText
        The highest role of the user, as text, for example 'Teller'.

    .PARAMETER UserName
        The user, as DOMAIN\name.

    .EXAMPLE
        $sidebar = New-PSBarUiSidebar -TabControl $tabs -TopBar $topBar -HostRole Endpoint -RoleText Teller -UserName 'BAR\test.teller'
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Only creates controls in memory; nothing outside the process changes.')]
    [CmdletBinding()]
    [OutputType([System.Object])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$TabControl,

        [object]$TopBar,

        [Parameter(Mandatory = $true)]
        [ValidateSet('Endpoint', 'Central')]
        [string]$HostRole,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$RoleText,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$UserName
    )

    $fontName = (Get-PSBarUiTheme).FontName
    $purpose = 'Tellen en voorraad'
    if ($HostRole -eq 'Central') { $purpose = 'Beheer' }
    $line = Get-PSBarUiColor -Name GridLine

    $sidebar = New-Object -TypeName System.Windows.Forms.Panel
    $sidebar.Name      = 'Sidebar'
    $sidebar.Dock      = [System.Windows.Forms.DockStyle]::Left
    $sidebar.Width     = 200
    $sidebar.BackColor = Get-PSBarUiColor -Name Surface
    $sidebar.Padding   = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 0, 0, 1, 0
    $sidebar.Tag       = @{ Line = $line }
    $sidebar.Add_Paint({
            param ($source, $paintArgs)
            $pen = New-Object -TypeName System.Drawing.Pen -ArgumentList $source.Tag.Line
            try { $paintArgs.Graphics.DrawLine($pen, $source.Width - 1, 0, $source.Width - 1, $source.Height) }
            finally { $pen.Dispose() }
        })

    # --- Logo ----------------------------------------------------------------------------------
    $logo = New-Object -TypeName System.Windows.Forms.Panel
    $logo.Name   = 'SidebarLogo'
    $logo.Dock   = [System.Windows.Forms.DockStyle]::Top
    $logo.Height = 72
    $mark = New-Object -TypeName System.Windows.Forms.Label
    $mark.Name      = 'SidebarMark'
    $mark.Text      = 'P'
    $mark.AutoSize  = $false
    $mark.Size      = New-Object -TypeName System.Drawing.Size -ArgumentList 36, 36
    $mark.Location  = New-Object -TypeName System.Drawing.Point -ArgumentList 16, 18
    $mark.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $mark.Font      = New-Object -TypeName System.Drawing.Font -ArgumentList $fontName, 14, ([System.Drawing.FontStyle]::Bold)
    $mark.BackColor = Get-PSBarUiColor -Name Accent
    $mark.ForeColor = Get-PSBarUiColor -Name AccentText
    $title = New-Object -TypeName System.Windows.Forms.Label
    $title.Name      = 'SidebarTitle'
    $title.Text      = 'PSBar'
    $title.AutoSize  = $true
    $title.Location  = New-Object -TypeName System.Drawing.Point -ArgumentList 60, 14
    $title.Font      = New-Object -TypeName System.Drawing.Font -ArgumentList $fontName, 14, ([System.Drawing.FontStyle]::Bold)
    $title.ForeColor = Get-PSBarUiColor -Name Text
    $subtitle = New-Object -TypeName System.Windows.Forms.Label
    $subtitle.Name      = 'SidebarSubtitle'
    $subtitle.Text      = $purpose
    $subtitle.AutoSize  = $true
    $subtitle.Location  = New-Object -TypeName System.Drawing.Point -ArgumentList 62, 40
    $subtitle.Font      = New-Object -TypeName System.Drawing.Font -ArgumentList $fontName, 9
    $subtitle.ForeColor = Get-PSBarUiColor -Name MutedText
    $logo.Controls.AddRange([System.Windows.Forms.Control[]]@($mark, $title, $subtitle))

    # --- MENU ----------------------------------------------------------------------------------
    $menu = New-Object -TypeName System.Windows.Forms.Label
    $menu.Name      = 'SidebarMenu'
    $menu.Text      = 'MENU'
    $menu.Dock      = [System.Windows.Forms.DockStyle]::Top
    $menu.Height    = 26
    $menu.Padding   = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 16, 0, 0, 0
    $menu.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $menu.Font      = New-Object -TypeName System.Drawing.Font -ArgumentList $fontName, 8, ([System.Drawing.FontStyle]::Bold)
    $menu.ForeColor = Get-PSBarUiColor -Name MutedText

    $navigation = New-PSBarUiNavigation -TabControl $TabControl -TopBar $TopBar

    # --- The user ------------------------------------------------------------------------------
    $user = New-Object -TypeName System.Windows.Forms.Panel
    $user.Name   = 'SidebarUser'
    $user.Dock   = [System.Windows.Forms.DockStyle]::Bottom
    $user.Height = 66
    $user.Tag    = @{ Line = $line }
    $user.Add_Paint({
            param ($source, $paintArgs)
            $pen = New-Object -TypeName System.Drawing.Pen -ArgumentList $source.Tag.Line
            try { $paintArgs.Graphics.DrawLine($pen, 12, 0, $source.Width - 12, 0) }
            finally { $pen.Dispose() }
        })
    $avatar = New-Object -TypeName System.Windows.Forms.Panel
    $avatar.Name     = 'SidebarAvatar'
    $avatar.Size     = New-Object -TypeName System.Drawing.Size -ArgumentList 36, 36
    $avatar.Location = New-Object -TypeName System.Drawing.Point -ArgumentList 14, 15
    $avatar.Tag = @{
        Initials = Get-PSBarUiMonogram -UserName $UserName
        Back     = Get-PSBarUiColor -Name Avatar
        Fore     = Get-PSBarUiColor -Name AvatarText
        Font     = New-Object -TypeName System.Drawing.Font -ArgumentList $fontName, 10, ([System.Drawing.FontStyle]::Bold)
    }
    # A circle: drawn smooth on the white of the side bar.
    $avatar.Add_Paint({
            param ($source, $paintArgs)
            $tag = $source.Tag
            $graphics = $paintArgs.Graphics
            $graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
            $back = New-Object -TypeName System.Drawing.SolidBrush -ArgumentList $tag.Back
            $fore = New-Object -TypeName System.Drawing.SolidBrush -ArgumentList $tag.Fore
            $format = New-Object -TypeName System.Drawing.StringFormat
            try {
                $format.Alignment     = [System.Drawing.StringAlignment]::Center
                $format.LineAlignment = [System.Drawing.StringAlignment]::Center
                $graphics.FillEllipse($back, 0, 0, $source.Width - 1, $source.Height - 1)
                $box = New-Object -TypeName System.Drawing.RectangleF -ArgumentList 0, 0, $source.Width, $source.Height
                $graphics.DrawString($tag.Initials, $tag.Font, $fore, $box, $format)
            }
            finally {
                $back.Dispose()
                $fore.Dispose()
                $format.Dispose()
            }
        })
    $userLabel = New-Object -TypeName System.Windows.Forms.Label
    $userLabel.Name      = 'SidebarUserName'
    $userLabel.Text      = $UserName
    $userLabel.AutoSize  = $false
    $userLabel.Size      = New-Object -TypeName System.Drawing.Size -ArgumentList 140, 18
    $userLabel.Location  = New-Object -TypeName System.Drawing.Point -ArgumentList 56, 14
    $userLabel.Font      = New-Object -TypeName System.Drawing.Font -ArgumentList $fontName, 9, ([System.Drawing.FontStyle]::Bold)
    $userLabel.ForeColor = Get-PSBarUiColor -Name Text
    $userLabel.AutoEllipsis = $true
    $roleLabel = New-Object -TypeName System.Windows.Forms.Label
    $roleLabel.Name      = 'SidebarUserRole'
    $roleLabel.Text      = "$RoleText - $env:COMPUTERNAME"
    $roleLabel.AutoSize  = $false
    $roleLabel.Size      = New-Object -TypeName System.Drawing.Size -ArgumentList 140, 18
    $roleLabel.Location  = New-Object -TypeName System.Drawing.Point -ArgumentList 56, 33
    $roleLabel.Font      = New-Object -TypeName System.Drawing.Font -ArgumentList $fontName, 8
    $roleLabel.ForeColor = Get-PSBarUiColor -Name MutedText
    $roleLabel.AutoEllipsis = $true
    $user.Controls.AddRange([System.Windows.Forms.Control[]]@($avatar, $userLabel, $roleLabel))

    # The control added last docks first: the user at the bottom, the logo
    # at the top, MENU below it, and the buttons fill what is left.
    $sidebar.Controls.Add($navigation)
    $sidebar.Controls.Add($menu)
    $sidebar.Controls.Add($logo)
    $sidebar.Controls.Add($user)
    $sidebar
}
