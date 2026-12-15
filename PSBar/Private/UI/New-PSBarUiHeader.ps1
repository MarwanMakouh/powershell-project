function New-PSBarUiHeader {
    <#
    .SYNOPSIS
        Makes the dark band at the top of the dashboard: the name of the program and who is working where.

    .DESCRIPTION
        A panel of at least 64 pixels high, docked at the top, in the dark
        Header colour:

          left    'PSBar' in large white letters, with below it what this
                  window is for: 'Tellen en voorraad' on a bar location,
                  'Beheer' on the central host
          right   the host and the user, and below it the role

        The same facts stay in the status bar; the band shows them where the
        eye starts, at the top.

    .PARAMETER HostRole
        The HostRole of this host: Endpoint or Central.

    .PARAMETER RoleText
        The highest role of the user, as text, for example 'Teller'.

    .PARAMETER UserName
        The user, as DOMAIN\name.

    .EXAMPLE
        $header = New-PSBarUiHeader -HostRole Endpoint -RoleText Teller -UserName 'BAR\test.teller'
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Only creates controls in memory; nothing outside the process changes.')]
    [CmdletBinding()]
    [OutputType([System.Object])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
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

    # The header grows with its text (AutoSize), so larger letters on a
    # screen with scaling (125 %, 150 %) are never cut off.
    $header = New-Object -TypeName System.Windows.Forms.Panel
    $header.Name         = 'Header'
    $header.Dock         = [System.Windows.Forms.DockStyle]::Top
    $header.AutoSize     = $true
    $header.AutoSizeMode = [System.Windows.Forms.AutoSizeMode]::GrowAndShrink
    $header.MinimumSize  = New-Object -TypeName System.Drawing.Size -ArgumentList 0, 64
    $header.Padding      = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 16, 8, 16, 8
    $header.BackColor    = Get-PSBarUiColor -Name Header

    # Left: the title with the subtitle below it, stacked.
    $left = New-Object -TypeName System.Windows.Forms.FlowLayoutPanel
    $left.Name          = 'HeaderLeft'
    $left.Dock          = [System.Windows.Forms.DockStyle]::Left
    $left.AutoSize      = $true
    $left.FlowDirection = [System.Windows.Forms.FlowDirection]::TopDown
    $left.WrapContents  = $false

    $title = New-Object -TypeName System.Windows.Forms.Label
    $title.Name      = 'HeaderTitle'
    $title.Text      = 'PSBar'
    $title.AutoSize  = $true
    $title.Margin    = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 0
    $title.Font      = New-Object -TypeName System.Drawing.Font -ArgumentList $fontName, 18, ([System.Drawing.FontStyle]::Bold)
    $title.ForeColor = Get-PSBarUiColor -Name HeaderText

    $subtitle = New-Object -TypeName System.Windows.Forms.Label
    $subtitle.Name      = 'HeaderSubtitle'
    $subtitle.Text      = $purpose
    $subtitle.AutoSize  = $true
    $subtitle.Margin    = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 3, 0, 0, 0
    $subtitle.Font      = New-Object -TypeName System.Drawing.Font -ArgumentList $fontName, 10
    $subtitle.ForeColor = Get-PSBarUiColor -Name HeaderSubtext

    $left.Controls.Add($title)
    $left.Controls.Add($subtitle)

    # Right: fills the rest of the band and keeps its text to the right.
    $context = New-Object -TypeName System.Windows.Forms.Label
    $context.Name      = 'HeaderContext'
    $context.Text      = "$env:COMPUTERNAME ($HostRole)  |  $UserName$([Environment]::NewLine)Rol: $RoleText"
    $context.AutoSize  = $false
    $context.Dock      = [System.Windows.Forms.DockStyle]::Fill
    $context.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
    $context.Font      = New-Object -TypeName System.Drawing.Font -ArgumentList $fontName, 10
    $context.ForeColor = Get-PSBarUiColor -Name HeaderSubtext

    # The control added last docks first: the left part, then the right
    # part fills what is left.
    $header.Controls.Add($context)
    $header.Controls.Add($left)
    $header
}
