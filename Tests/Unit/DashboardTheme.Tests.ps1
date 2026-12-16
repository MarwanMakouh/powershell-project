BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

    # Contrast ratio of WCAG 2.1 between two '#RRGGBB' colours: 1 (none) to 21 (black on white).
    function Get-ContrastRatio {
        param ([string]$Foreground, [string]$Background)
        $luminance = foreach ($hex in $Foreground, $Background) {
            $parts = foreach ($offset in 1, 3, 5) {
                $value = [Convert]::ToInt32($hex.Substring($offset, 2), 16) / 255
                if ($value -le 0.03928) { $value / 12.92 } else { [math]::Pow(($value + 0.055) / 1.055, 2.4) }
            }
            (0.2126 * $parts[0]) + (0.7152 * $parts[1]) + (0.0722 * $parts[2])
        }
        $light = [math]::Max($luminance[0], $luminance[1])
        $dark  = [math]::Min($luminance[0], $luminance[1])
        ($light + 0.05) / ($dark + 0.05)
    }
}

Describe 'Get-PSBarUiTheme' {
    BeforeAll {
        $theme = InModuleScope PSBar { Get-PSBarUiTheme }
    }

    It 'uses Segoe UI and gives every colour as #RRGGBB' {
        $theme.FontName | Should -Be 'Segoe UI'
        foreach ($name in $theme.Colors.Keys) {
            $theme.Colors[$name] | Should -Match '^#[0-9A-F]{6}$' -Because "$name must be #RRGGBB"
        }
    }

    It 'has every colour the dashboard asks for' {
        $used = 'Background', 'Surface', 'Border', 'GridLine', 'TableHeader', 'TableHeaderText', 'Text',
                'MutedText', 'Accent', 'AccentHover', 'AccentPressed', 'AccentText', 'Selection', 'NavActive',
                'NavActiveText', 'Initial', 'InitialText', 'Avatar', 'AvatarText', 'SecondaryHover',
                'SecondaryPressed', 'Disabled', 'Success', 'Warning', 'Danger', 'Neutral', 'DotBlue', 'DotGreen',
                'DotAmber', 'DotRed', 'DotGrey', 'WarningText', 'DangerText', 'SegmentActive', 'SegmentActiveText',
                'Input', 'InputActive'
        foreach ($name in $used) { $theme.Colors.Contains($name) | Should -BeTrue -Because "the dashboard uses $name" }
    }

    It 'keeps text readable: every pair of text and background has a contrast of at least 4.5 (WCAG AA)' {
        $pairs = @(
            @{ Foreground = 'Text'; Background = 'Surface' }
            @{ Foreground = 'Text'; Background = 'Background' }
            @{ Foreground = 'Text'; Background = 'Selection' }
            @{ Foreground = 'Text'; Background = 'Success' }
            @{ Foreground = 'Text'; Background = 'Warning' }
            @{ Foreground = 'Text'; Background = 'Danger' }
            @{ Foreground = 'Text'; Background = 'Neutral' }
            @{ Foreground = 'Text'; Background = 'Input' }
            @{ Foreground = 'Text'; Background = 'InputActive' }
            @{ Foreground = 'Text'; Background = 'SecondaryHover' }
            @{ Foreground = 'MutedText'; Background = 'Surface' }
            @{ Foreground = 'MutedText'; Background = 'Background' }
            @{ Foreground = 'TableHeaderText'; Background = 'TableHeader' }
            @{ Foreground = 'AccentText'; Background = 'Accent' }
            @{ Foreground = 'AccentText'; Background = 'AccentHover' }
            @{ Foreground = 'NavActiveText'; Background = 'NavActive' }
            @{ Foreground = 'InitialText'; Background = 'Initial' }
            @{ Foreground = 'AvatarText'; Background = 'Avatar' }
            @{ Foreground = 'WarningText'; Background = 'Surface' }
            @{ Foreground = 'WarningText'; Background = 'Background' }
            @{ Foreground = 'DangerText'; Background = 'Surface' }
            @{ Foreground = 'SegmentActiveText'; Background = 'SegmentActive' }
        )
        $problems = @(foreach ($pair in $pairs) {
                $ratio = Get-ContrastRatio -Foreground $theme.Colors[$pair.Foreground] -Background $theme.Colors[$pair.Background]
                if ($ratio -lt 4.5) { '{0} on {1}: {2:N2}' -f $pair.Foreground, $pair.Background, $ratio }
            })

        $problems | Should -BeNullOrEmpty
    }
}

# Builds real WinForms controls, without showing them: only on Windows.
Describe 'The modern look of the dashboard' -Skip:([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
    BeforeAll {
        InModuleScope PSBar { Import-PSBarUiAssembly }
        function Get-ThemeArgb {
            param ([string]$Name)
            (InModuleScope PSBar -Parameters @{ Name = $Name } { Get-PSBarUiColor -Name $Name }).ToArgb()
        }
    }

    Context 'Get-PSBarUiColor' {
        It 'turns the hexadecimal text of the theme into a colour' {
            $accent = InModuleScope PSBar { Get-PSBarUiColor -Name Accent }
            $accent.R | Should -Be 79
            $accent.G | Should -Be 70
            $accent.B | Should -Be 229
        }

        It 'refuses an unknown name instead of giving black or transparent' {
            { InModuleScope PSBar { Get-PSBarUiColor -Name 'Accnet' } } | Should -Throw '*no colour named*Accnet*'
        }
    }

    Context 'Set-PSBarUiButtonStyle' {
        It 'makes a primary button flat and blue, and grey while it is disabled' {
            $button = New-Object -TypeName System.Windows.Forms.Button
            try {
                InModuleScope PSBar -Parameters @{ Button = $button } { Set-PSBarUiButtonStyle -Button $Button -Kind Primary }

                $button.FlatStyle | Should -Be ([System.Windows.Forms.FlatStyle]::Flat)
                $button.BackColor.ToArgb() | Should -Be (Get-ThemeArgb -Name Accent)
                $button.ForeColor.ToArgb() | Should -Be (Get-ThemeArgb -Name AccentText)
                $button.FlatAppearance.MouseOverBackColor.ToArgb() | Should -Be (Get-ThemeArgb -Name AccentHover)
                $button.Cursor | Should -Be ([System.Windows.Forms.Cursors]::Hand)

                $button.Enabled = $false
                $button.BackColor.ToArgb() | Should -Be (Get-ThemeArgb -Name Disabled)
                $button.Enabled = $true
                $button.BackColor.ToArgb() | Should -Be (Get-ThemeArgb -Name Accent)
            }
            finally {
                $button.Dispose()
            }
        }

        It 'makes a secondary button white with a grey border, also when it starts disabled' {
            $button = New-Object -TypeName System.Windows.Forms.Button
            try {
                $button.Enabled = $false
                InModuleScope PSBar -Parameters @{ Button = $button } { Set-PSBarUiButtonStyle -Button $Button }

                $button.BackColor.ToArgb() | Should -Be (Get-ThemeArgb -Name Disabled)
                $button.FlatAppearance.BorderColor.ToArgb() | Should -Be (Get-ThemeArgb -Name Border)
                $button.Enabled = $true
                $button.BackColor.ToArgb() | Should -Be (Get-ThemeArgb -Name Surface)
                $button.ForeColor.ToArgb() | Should -Be (Get-ThemeArgb -Name Text)
            }
            finally {
                $button.Dispose()
            }
        }
    }

    Context 'New-PSBarUiSidebar and New-PSBarUiTopBar' {
        BeforeEach {
            $tabControl = New-Object -TypeName System.Windows.Forms.TabControl
            foreach ($spec in @(@('Count', 'Tellen', 'PSBAR-CAFE > de telling van vandaag'), @('Stock', 'Voorraad', 'PSBAR-CAFE > voorraad'))) {
                $page = New-Object -TypeName System.Windows.Forms.TabPage
                $page.Name = $spec[0]
                $page.Text = $spec[1]
                $page.AccessibleDescription = $spec[2]
                $tabControl.TabPages.Add($page)
            }
            $tabControl.SelectedIndex = 0
        }

        AfterEach {
            $tabControl.Dispose()
        }

        It 'shows <Purpose> on a <HostRole> host, the tabs, and the user with initials and role' -ForEach @(
            @{ HostRole = 'Endpoint'; Purpose = 'Tellen en voorraad' }
            @{ HostRole = 'Central'; Purpose = 'Beheer' }
        ) {
            $parts = InModuleScope PSBar -Parameters @{ TabControl = $tabControl; HostRole = $HostRole } {
                $topBar = New-PSBarUiTopBar
                $sidebar = New-PSBarUiSidebar -TabControl $TabControl -TopBar $topBar -HostRole $HostRole -RoleText 'Teller' -UserName 'BAR\test.teller'
                @{ TopBar = $topBar; Sidebar = $sidebar }
            }
            try {
                $sidebar = $parts.Sidebar
                $sidebar.Dock | Should -Be ([System.Windows.Forms.DockStyle]::Left)
                $sidebar.BackColor.ToArgb() | Should -Be (Get-ThemeArgb -Name Surface)
                $sidebar.Controls.Find('SidebarTitle', $true)[0].Text | Should -Be 'PSBar'
                $sidebar.Controls.Find('SidebarSubtitle', $true)[0].Text | Should -Be $Purpose
                $sidebar.Controls.Find('SidebarMark', $true)[0].BackColor.ToArgb() | Should -Be (Get-ThemeArgb -Name Accent)
                $sidebar.Controls.Find('SidebarAvatar', $true)[0].Tag.Initials | Should -Be 'TT'
                $sidebar.Controls.Find('SidebarUserName', $true)[0].Text | Should -Be 'BAR\test.teller'
                $sidebar.Controls.Find('SidebarUserRole', $true)[0].Text | Should -Be "Teller - $env:COMPUTERNAME"
                @($sidebar.Controls.Find('Navigation', $true)[0].Controls | ForEach-Object { $_.Text }) -join ',' | Should -Be 'Tellen,Voorraad'

                # The top bar shows the title and the subtitle of the visible page.
                $parts.TopBar.Controls.Find('TopBarTitle', $true)[0].Text | Should -Be 'Tellen'
                $parts.TopBar.Controls.Find('TopBarSubtitle', $true)[0].Text | Should -Be 'PSBAR-CAFE > de telling van vandaag'
            }
            finally {
                $parts.Sidebar.Dispose()
                $parts.TopBar.Dispose()
            }
        }
    }

    Context 'New-PSBarUiNavigation and Update-PSBarUiNavigation' {
        BeforeEach {
            $tabControl = New-Object -TypeName System.Windows.Forms.TabControl
            foreach ($spec in @(@('Stock', 'Voorraad'), @('Order', 'Bestellen'), @('Status', 'Status'))) {
                $page = New-Object -TypeName System.Windows.Forms.TabPage
                $page.Name = $spec[0]
                $page.Text = $spec[1]
                $tabControl.TabPages.Add($page)
            }
            $tabControl.SelectedIndex = 0
        }

        AfterEach {
            $tabControl.Dispose()
        }

        It 'makes one button per tab page, and the button of the visible page light indigo with an indigo square' {
            $navigation = InModuleScope PSBar -Parameters @{ TabControl = $tabControl } { New-PSBarUiNavigation -TabControl $TabControl }
            try {
                @($navigation.Controls | ForEach-Object { $_.Name }) -join ',' | Should -Be 'NavStock,NavOrder,NavStatus'
                @($navigation.Controls | ForEach-Object { $_.Text }) -join ',' | Should -Be 'Voorraad,Bestellen,Status'
                $navigation.Controls['NavStock'].Tag.Page | Should -Be $tabControl.TabPages['Stock']
                $tabControl.Tag.Navigation | Should -Be $navigation

                $navigation.Controls['NavStock'].BackColor.ToArgb() | Should -Be (Get-ThemeArgb -Name NavActive)
                $navigation.Controls['NavStock'].Tag.SquareBack.ToArgb() | Should -Be (Get-ThemeArgb -Name Accent)
                $navigation.Controls['NavStock'].Tag.Letter | Should -Be 'V'
                $navigation.Controls['NavStock'].Font.Bold | Should -BeTrue
                $navigation.Controls['NavOrder'].BackColor.ToArgb() | Should -Be (Get-ThemeArgb -Name Surface)
                $navigation.Controls['NavOrder'].Font.Bold | Should -BeFalse
            }
            finally {
                $navigation.Dispose()
            }
        }

        It 'moves the mark to the button of the page that becomes visible' {
            $navigation = InModuleScope PSBar -Parameters @{ TabControl = $tabControl } { New-PSBarUiNavigation -TabControl $TabControl }
            try {
                $tabControl.SelectedIndex = 2
                InModuleScope PSBar -Parameters @{ TabControl = $tabControl } { Update-PSBarUiNavigation -TabControl $TabControl }

                $navigation.Controls['NavStatus'].BackColor.ToArgb() | Should -Be (Get-ThemeArgb -Name NavActive)
                $navigation.Controls['NavStatus'].ForeColor.ToArgb() | Should -Be (Get-ThemeArgb -Name NavActiveText)
                $navigation.Controls['NavStock'].BackColor.ToArgb() | Should -Be (Get-ThemeArgb -Name Surface)
                $navigation.Controls['NavStock'].ForeColor.ToArgb() | Should -Be (Get-ThemeArgb -Name Text)
                $navigation.Controls['NavStock'].Tag.SquareBack.ToArgb() | Should -Be (Get-ThemeArgb -Name Initial)
            }
            finally {
                $navigation.Dispose()
            }
        }

        It 'does nothing for a TabControl without navigation' {
            { InModuleScope PSBar -Parameters @{ TabControl = $tabControl } { Update-PSBarUiNavigation -TabControl $TabControl } } | Should -Not -Throw
        }
    }

    Context 'Set-PSBarUiRowColor with a colour of the theme' {
        It 'colours the row with the theme colour, and a darker shade of it when selected' {
            $grid = New-Object -TypeName System.Windows.Forms.DataGridView
            try {
                $null = $grid.Columns.Add('Host', 'Host')
                $null = $grid.Rows.Add('PSBAR-CAFE')
                InModuleScope PSBar -Parameters @{ Row = $grid.Rows[0] } { Set-PSBarUiRowColor -Row $Row -Color Danger }

                $danger = InModuleScope PSBar { Get-PSBarUiColor -Name Danger }
                $style = $grid.Rows[0].DefaultCellStyle
                $style.BackColor.ToArgb() | Should -Be $danger.ToArgb()
                $style.SelectionBackColor.R | Should -Be ([int]($danger.R * 0.8))
                $style.SelectionForeColor.ToArgb() | Should -Be (Get-ThemeArgb -Name Text)
            }
            finally {
                $grid.Dispose()
            }
        }
    }
}
