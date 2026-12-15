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
        $used = 'Header', 'HeaderText', 'HeaderSubtext', 'Background', 'Surface', 'Border', 'GridLine',
                'TableHeader', 'TableHeaderText', 'Text', 'MutedText', 'Accent', 'AccentHover', 'AccentPressed',
                'AccentText', 'Selection', 'SecondaryHover', 'SecondaryPressed', 'Disabled', 'Success',
                'Warning', 'Danger', 'Neutral', 'WarningText', 'Input', 'InputActive'
        foreach ($name in $used) { $theme.Colors.Contains($name) | Should -BeTrue -Because "the dashboard uses $name" }
    }

    It 'keeps text readable: <Foreground> on <Background> has a contrast of at least 4.5 (WCAG AA)' -ForEach @(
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
        @{ Foreground = 'TableHeaderText'; Background = 'TableHeader' }
        @{ Foreground = 'AccentText'; Background = 'Accent' }
        @{ Foreground = 'AccentText'; Background = 'AccentHover' }
        @{ Foreground = 'HeaderText'; Background = 'Header' }
        @{ Foreground = 'HeaderSubtext'; Background = 'Header' }
        @{ Foreground = 'WarningText'; Background = 'Surface' }
    ) {
        Get-ContrastRatio -Foreground $theme.Colors[$Foreground] -Background $theme.Colors[$Background] | Should -BeGreaterOrEqual 4.5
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
            $accent.R | Should -Be 37
            $accent.G | Should -Be 99
            $accent.B | Should -Be 235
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

    Context 'New-PSBarUiHeader' {
        It 'shows <Purpose> on a <HostRole> host, with the user and the role' -ForEach @(
            @{ HostRole = 'Endpoint'; Purpose = 'Tellen en voorraad' }
            @{ HostRole = 'Central'; Purpose = 'Beheer' }
        ) {
            $header = InModuleScope PSBar -Parameters @{ HostRole = $HostRole } {
                New-PSBarUiHeader -HostRole $HostRole -RoleText 'Teller' -UserName 'BAR\test.teller'
            }
            try {
                $header.Dock | Should -Be ([System.Windows.Forms.DockStyle]::Top)
                $header.BackColor.ToArgb() | Should -Be (Get-ThemeArgb -Name Header)
                $header.Controls.Find('HeaderTitle', $true)[0].Text | Should -Be 'PSBar'
                $header.Controls.Find('HeaderSubtitle', $true)[0].Text | Should -Be $Purpose
                $context = $header.Controls.Find('HeaderContext', $true)[0].Text
                $context | Should -Match ([regex]::Escape("$env:COMPUTERNAME ($HostRole)"))
                $context | Should -Match ([regex]::Escape('BAR\test.teller'))
                $context | Should -Match 'Rol: Teller'
            }
            finally {
                $header.Dispose()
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

        It 'makes one button per tab page, and the button of the visible page blue' {
            $navigation = InModuleScope PSBar -Parameters @{ TabControl = $tabControl } { New-PSBarUiNavigation -TabControl $TabControl }
            try {
                @($navigation.Controls | ForEach-Object { $_.Name }) -join ',' | Should -Be 'NavStock,NavOrder,NavStatus'
                @($navigation.Controls | ForEach-Object { $_.Text }) -join ',' | Should -Be 'Voorraad,Bestellen,Status'
                $navigation.Controls['NavStock'].Tag.Page | Should -Be $tabControl.TabPages['Stock']
                $tabControl.Tag.Navigation | Should -Be $navigation

                $navigation.Controls['NavStock'].BackColor.ToArgb() | Should -Be (Get-ThemeArgb -Name Accent)
                $navigation.Controls['NavOrder'].BackColor.ToArgb() | Should -Be (Get-ThemeArgb -Name Background)
            }
            finally {
                $navigation.Dispose()
            }
        }

        It 'moves the blue to the button of the page that becomes visible' {
            $navigation = InModuleScope PSBar -Parameters @{ TabControl = $tabControl } { New-PSBarUiNavigation -TabControl $TabControl }
            try {
                $tabControl.SelectedIndex = 2
                InModuleScope PSBar -Parameters @{ TabControl = $tabControl } { Update-PSBarUiNavigation -TabControl $TabControl }

                $navigation.Controls['NavStatus'].BackColor.ToArgb() | Should -Be (Get-ThemeArgb -Name Accent)
                $navigation.Controls['NavStatus'].ForeColor.ToArgb() | Should -Be (Get-ThemeArgb -Name AccentText)
                $navigation.Controls['NavStock'].BackColor.ToArgb() | Should -Be (Get-ThemeArgb -Name Background)
                $navigation.Controls['NavStock'].ForeColor.ToArgb() | Should -Be (Get-ThemeArgb -Name Text)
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
