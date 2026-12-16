BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force
}

Describe 'Get-PSBarUiMonogram' {
    It 'gives <Expected> for <UserName>' -ForEach @(
        @{ UserName = 'BAR\test.teller'; Expected = 'TT' }
        @{ UserName = 'BAR\Administrator'; Expected = 'AD' }
        @{ UserName = 'jan-de.smet'; Expected = 'JD' }
        @{ UserName = 'BAR\x'; Expected = 'X' }
        @{ UserName = 'BAR\'; Expected = '?' }
        @{ UserName = ''; Expected = '?' }
    ) {
        InModuleScope PSBar -Parameters @{ UserName = $UserName } { Get-PSBarUiMonogram -UserName $UserName } | Should -Be $Expected
    }
}

Describe 'Get-PSBarUiLatestTime' {
    It 'shows the latest of several UTC times in local time, and skips what is no time' {
        $expected = ([datetime]::SpecifyKind([datetime]'2026-12-14T21:10:00', [DateTimeKind]::Utc)).ToLocalTime().ToString('dd-MM-yyyy HH:mm')
        $value = @('2026-12-13T21:00:00Z', $null, 'no time', [datetime]::SpecifyKind([datetime]'2026-12-14T21:10:00', [DateTimeKind]::Utc), '')
        InModuleScope PSBar -Parameters @{ Value = $value } { Get-PSBarUiLatestTime -Value $Value } | Should -Be $expected
    }

    It 'gives - without any time' {
        InModuleScope PSBar { Get-PSBarUiLatestTime -Value @() } | Should -Be '-'
        InModuleScope PSBar { Get-PSBarUiLatestTime -Value @($null, '') } | Should -Be '-'
    }
}

Describe 'Get-PSBarCountSummary' {
    It 'counts the products, the valid and the wrong cells, and shows the latest count' {
        $lines = @(
            [PSCustomObject]@{ Product = 'Cola'; LastCountUtc = '2026-12-14T21:10:00Z' }
            [PSCustomObject]@{ Product = 'Water'; LastCountUtc = $null }
            [PSCustomObject]@{ Product = 'Chips'; LastCountUtc = '2026-12-13T21:10:00Z' }
        )
        $rows = @(
            [PSCustomObject]@{ ProductName = 'Cola'; Text = '18' }
            [PSCustomObject]@{ ProductName = 'Water'; Text = '2,5' }
            [PSCustomObject]@{ ProductName = 'Chips'; Text = '' }
        )

        $summary = InModuleScope PSBar -Parameters @{ Line = $lines; Row = $rows } { Get-PSBarCountSummary -Line $Line -Row $Row }

        $summary.Products | Should -Be '3'
        $summary.Filled | Should -Be '1'
        $summary.Invalid | Should -Be '1'
        $summary.LastCount | Should -Be (([datetime]::SpecifyKind([datetime]'2026-12-14T21:10:00', [DateTimeKind]::Utc)).ToLocalTime().ToString('dd-MM-yyyy HH:mm'))
        @($summary.Keys) -join ',' | Should -Be 'Products,Filled,Invalid,LastCount'
    }

    It 'gives zeros and - for an empty table' {
        $summary = InModuleScope PSBar { Get-PSBarCountSummary -Line @() -Row @() }
        $summary.Products | Should -Be '0'
        $summary.Filled | Should -Be '0'
        $summary.LastCount | Should -Be '-'
    }
}

Describe 'Get-PSBarStockSummary' {
    BeforeAll {
        $lines = @(
            [PSCustomObject]@{ Location = 'Cafetaria'; Product = 'Cola'; CurrentStock = 20; BelowMinimum = $false; LastCountUtc = '2026-12-14T21:10:00Z' }
            [PSCustomObject]@{ Location = 'Afdelingsbar'; Product = 'Cola'; CurrentStock = 3; BelowMinimum = $true; LastCountUtc = '2026-12-14T20:00:00Z' }
            [PSCustomObject]@{ Location = 'Cafetaria'; Product = 'Chips'; CurrentStock = $null; BelowMinimum = $null; LastCountUtc = $null }
        )
    }

    It 'counts different products, below the minimum and never counted, with the latest count on a bar location' {
        $summary = InModuleScope PSBar -Parameters @{ Line = $lines } { Get-PSBarStockSummary -Line $Line }
        $summary.Products | Should -Be '2'
        $summary.Below | Should -Be '1'
        $summary.NoCount | Should -Be '1'
        $summary.Contains('LastCount') | Should -BeTrue
        $summary.Contains('Locations') | Should -BeFalse
    }

    It 'gives the number of locations instead of the latest count on the central host' {
        $summary = InModuleScope PSBar -Parameters @{ Line = $lines } { Get-PSBarStockSummary -Line $Line -IsCentral }
        $summary.Locations | Should -Be '2'
        $summary.Contains('LastCount') | Should -BeFalse
    }
}

Describe 'Get-PSBarOrderSummary' {
    It 'counts the lines, the suppliers and the lines with an activity, and adds up the quantity with a dot per thousand' {
        $lines = @(
            [PSCustomObject]@{ Supplier = 'Spadel'; OrderQuantity = 1000; PlannedActivities = '' }
            [PSCustomObject]@{ Supplier = 'AB InBev'; OrderQuantity = 102; PlannedActivities = 'Kerstfeest' }
            [PSCustomObject]@{ Supplier = 'Spadel'; OrderQuantity = 24; PlannedActivities = $null }
        )
        $summary = InModuleScope PSBar -Parameters @{ Line = $lines } { Get-PSBarOrderSummary -Line $Line }
        $summary.Lines | Should -Be '3'
        $summary.Suppliers | Should -Be '2'
        $summary.Quantity | Should -Be '1.126'
        $summary.WithActivity | Should -Be '1'
    }

    It 'gives 0 activities for a proposal without the column PlannedActivities' {
        $lines = @([PSCustomObject]@{ Supplier = 'Spadel'; OrderQuantity = 24 })
        (InModuleScope PSBar -Parameters @{ Line = $lines } { Get-PSBarOrderSummary -Line $Line }).WithActivity | Should -Be '0'
    }
}

Describe 'Get-PSBarStatusSummary' {
    It 'counts the hosts per status, case-insensitive' {
        $results = @(
            [PSCustomObject]@{ Status = 'Healthy' }
            [PSCustomObject]@{ Status = 'warning' }
            [PSCustomObject]@{ Status = 'Unreachable' }
            [PSCustomObject]@{ Status = 'Unknown' }
        )
        $summary = InModuleScope PSBar -Parameters @{ Result = $results } { Get-PSBarStatusSummary -Result $Result }
        $summary.Hosts | Should -Be '4'
        $summary.Healthy | Should -Be '1'
        $summary.Warning | Should -Be '1'
        $summary.Unreachable | Should -Be '1'
    }
}

# Builds real WinForms controls, without showing them: only on Windows.
Describe 'The summary bar' -Skip:([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
    BeforeAll {
        InModuleScope PSBar { Import-PSBarUiAssembly }
    }

    It 'makes a part per figure that starts as -, and fills in the known figures only' {
        $area = InModuleScope PSBar {
            New-PSBarUiSummaryBar -Item @(
                @{ Name = 'Hosts'; Label = 'Hosts'; Dot = 'DotBlue' }
                @{ Name = 'Healthy'; Label = 'Healthy'; Dot = 'DotGreen' }
            )
        }
        try {
            $area.Dock | Should -Be ([System.Windows.Forms.DockStyle]::Top)
            $area.Controls.Find('SummaryBar', $true)[0].ColumnCount | Should -Be 2
            $area.Controls.Find('SummaryLabelHealthy', $true)[0].Text | Should -Be 'Healthy'
            $area.Controls.Find('SummaryHosts', $true)[0].Text | Should -Be '-'
            $area.Controls.Find('SummaryDotHealthy', $true)[0].Tag.ToArgb() | Should -Be (InModuleScope PSBar { Get-PSBarUiColor -Name DotGreen }).ToArgb()

            InModuleScope PSBar -Parameters @{ Area = $area } { Set-PSBarUiSummary -Bar $Area -Value ([ordered]@{ Hosts = '3'; Healthy = '1'; Missing = '9' }) }

            $area.Controls.Find('SummaryHosts', $true)[0].Text | Should -Be '3'
            $area.Controls.Find('SummaryHealthy', $true)[0].Text | Should -Be '1'
        }
        finally {
            $area.Dispose()
        }
    }

    It 'follows the typing on the tab Tellen: a wrong cell counts as Fout' {
        $form = New-Object -TypeName System.Windows.Forms.Form
        try {
            $page = InModuleScope PSBar -Parameters @{ Form = $form } { New-PSBarCountTab -Form $Form }
            $grid = $page.Controls['CountGrid']
            $null = $grid.Rows.Add('Cola', 'Frisdrank', '10', '')
            $null = $grid.Rows.Add('Water', 'Water', '-', '')
            $cell = $grid.Rows[0].Cells['NewCount']
            $cell.Value = '2,5'

            $null = InModuleScope PSBar -Parameters @{ Grid = $grid; Cell = $cell } { Set-PSBarCountCellState -Grid $Grid -Cell $Cell -Text '2,5' }

            $page.Controls.Find('SummaryProducts', $true)[0].Text | Should -Be '2'
            $page.Controls.Find('SummaryInvalid', $true)[0].Text | Should -Be '1'
            $page.Controls.Find('SummaryFilled', $true)[0].Text | Should -Be '0'
            $page.AccessibleDescription | Should -BeLike "$env:COMPUTERNAME *"
        }
        finally {
            $form.Dispose()
        }
    }
}
