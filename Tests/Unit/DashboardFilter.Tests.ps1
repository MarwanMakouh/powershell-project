BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force
}

Describe 'Get-PSBarUiFilterOption' {
    It 'puts Alle first, then every value once, sorted, without empty values' {
        $options = @(InModuleScope PSBar { Get-PSBarUiFilterOption -Value 'Water', 'Bier', 'water', '', $null, ' Bier ' })
        $options | Should -Be @('Alle', 'Bier', 'Water')
    }

    It 'gives only Alle without values' {
        @(InModuleScope PSBar { Get-PSBarUiFilterOption -Value @() }) | Should -Be @('Alle')
    }
}

# Builds real WinForms controls, without showing them: only on Windows.
Describe 'The filter buttons' -Skip:([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
    BeforeAll {
        InModuleScope PSBar { Import-PSBarUiAssembly }
        function Get-ThemeArgb {
            param ([string]$Name)
            (InModuleScope PSBar -Parameters @{ Name = $Name } { Get-PSBarUiColor -Name $Name }).ToArgb()
        }
    }

    It 'marks the first option, and a click on another one marks it and runs OnChange once' {
        $context = @{ Calls = 0 }
        $segment = InModuleScope PSBar -Parameters @{ Context = $context } {
            New-PSBarUiSegment -Name 'Test' -Option 'Alle', 'Problemen' -Context $Context -OnChange { param ($state) $state.Calls++ }
        }
        try {
            $segment.Tag.Selected | Should -Be 'Alle'
            $segment.Controls['Test_Alle'].BackColor.ToArgb() | Should -Be (Get-ThemeArgb -Name SegmentActive)
            $segment.Controls['Test_Problemen'].BackColor.ToArgb() | Should -Be (Get-ThemeArgb -Name Surface)

            InModuleScope PSBar -Parameters @{ Segment = $segment } { Select-PSBarUiSegment -Segment $Segment -Value 'Problemen' }

            $segment.Tag.Selected | Should -Be 'Problemen'
            $segment.Controls['Test_Problemen'].ForeColor.ToArgb() | Should -Be (Get-ThemeArgb -Name SegmentActiveText)
            $segment.Controls['Test_Alle'].BackColor.ToArgb() | Should -Be (Get-ThemeArgb -Name Surface)
            $context.Calls | Should -Be 1

            # The same choice again, an unknown one, or -Silent: no OnChange.
            InModuleScope PSBar -Parameters @{ Segment = $segment } {
                Select-PSBarUiSegment -Segment $Segment -Value 'Problemen'
                Select-PSBarUiSegment -Segment $Segment -Value 'Onbekend'
                Select-PSBarUiSegment -Segment $Segment -Value 'Alle' -Silent
            }
            $context.Calls | Should -Be 1
            $segment.Tag.Selected | Should -Be 'Alle'
        }
        finally {
            $segment.Dispose()
        }
    }

    It 'keeps the choice when the options change, and falls back to the first one when it is gone' {
        $segment = InModuleScope PSBar { New-PSBarUiSegment -Name 'Loc' -Option 'Alle', 'Cafetaria', 'Afdelingsbar' -Selected 'Cafetaria' }
        try {
            $segment.Tag.Selected | Should -Be 'Cafetaria'
            InModuleScope PSBar -Parameters @{ Segment = $segment } { Set-PSBarUiSegmentOption -Segment $Segment -Option 'Alle', 'Cafetaria' }
            $segment.Tag.Selected | Should -Be 'Cafetaria'
            $segment.Controls.Count | Should -Be 2

            InModuleScope PSBar -Parameters @{ Segment = $segment } { Set-PSBarUiSegmentOption -Segment $Segment -Option 'Alle', 'Feestzaal' }
            $segment.Tag.Selected | Should -Be 'Alle'
        }
        finally {
            $segment.Dispose()
        }
    }

    It 'hides the rows of other categories on Tellen, keeps what was typed, and shows all again with Alle' {
        $form = New-Object -TypeName System.Windows.Forms.Form
        try {
            $page = InModuleScope PSBar -Parameters @{ Form = $form } { New-PSBarCountTab -Form $Form }
            $grid = $page.Controls['CountGrid']
            $null = $grid.Rows.Add('Cola', 'Frisdrank', '10', '12')
            $null = $grid.Rows.Add('Spa', 'Water', '5', '')
            $null = $grid.Rows.Add('Fanta', 'Frisdrank', '8', '')
            $filter = $grid.Tag.CategoryFilter
            InModuleScope PSBar -Parameters @{ Segment = $filter } { Set-PSBarUiSegmentOption -Segment $Segment -Option (Get-PSBarUiFilterOption -Value 'Frisdrank', 'Water') }
            @($filter.Controls | ForEach-Object { $_.Text }) | Should -Be @('Alle', 'Frisdrank', 'Water')

            InModuleScope PSBar -Parameters @{ Segment = $filter } { Select-PSBarUiSegment -Segment $Segment -Value 'Water' }

            @($grid.Rows | Where-Object { $_.Visible } | ForEach-Object { $_.Cells['Product'].Value }) | Should -Be @('Spa')
            $grid.Rows[0].Cells['NewCount'].Value | Should -Be '12'

            InModuleScope PSBar -Parameters @{ Segment = $filter } { Select-PSBarUiSegment -Segment $Segment -Value 'Alle' }
            @($grid.Rows | Where-Object { $_.Visible }).Count | Should -Be 3
        }
        finally {
            $form.Dispose()
        }
    }
}
