BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

    # Measure-PSBarOrderQuantity is private: run it inside the module. A pure
    # function, so no mocks and no database.
    function Invoke-OrderQuantity {
        param ([hashtable]$Arguments)
        InModuleScope PSBar -Parameters @{ Arguments = $Arguments } {
            Measure-PSBarOrderQuantity @Arguments
        }
    }
}

Describe 'Measure-PSBarOrderQuantity' {
    It '4 per day, lead time 2, frequency 7, minimum 24, stock 30, pack 24: 2 packs, 48 units' {
        $result = Invoke-OrderQuantity @{ AvgPerDay = 4; LeadTimeDays = 2; ReviewDays = 7; MinStock = 24; CurrentStock = 30; PackSize = 24 }

        $result.TargetStock | Should -Be 60      # 4 x (2 + 7) + 24
        $result.Needed | Should -Be 30
        $result.Packs | Should -Be 2
        $result.OrderQuantity | Should -Be 48
        $result.Reason | Should -Be 'Consumption'
    }

    It 'orders nothing when the stock is well above the target: Sufficient' {
        $result = Invoke-OrderQuantity @{ AvgPerDay = 4; LeadTimeDays = 2; ReviewDays = 7; MinStock = 24; CurrentStock = 200; PackSize = 24 }

        $result.Needed | Should -Be 0
        $result.Packs | Should -Be 0
        $result.OrderQuantity | Should -Be 0
        $result.Reason | Should -Be 'Sufficient'
    }

    It 'orders nothing when the stock is exactly the target' {
        $result = Invoke-OrderQuantity @{ AvgPerDay = 4; LeadTimeDays = 2; ReviewDays = 7; MinStock = 24; CurrentStock = 60; PackSize = 24 }

        $result.OrderQuantity | Should -Be 0
        $result.Reason | Should -Be 'Sufficient'
    }

    It 'still orders one full pack when only 1 is needed' {
        # Target 1 x (0 + 7) + 0 = 7, stock 6: needed 1.
        $result = Invoke-OrderQuantity @{ AvgPerDay = 1; LeadTimeDays = 0; ReviewDays = 7; MinStock = 0; CurrentStock = 6; PackSize = 24 }

        $result.Needed | Should -Be 1
        $result.Packs | Should -Be 1
        $result.OrderQuantity | Should -Be 24
    }

    It 'without history, stock 5, minimum 24, pack 24: orders 24 with NoHistory' {
        $result = Invoke-OrderQuantity @{ AvgPerDay = $null; LeadTimeDays = 2; ReviewDays = 7; MinStock = 24; CurrentStock = 5; PackSize = 24 }

        $result.TargetStock | Should -Be 24
        $result.Needed | Should -Be 19
        $result.Packs | Should -Be 1
        $result.OrderQuantity | Should -Be 24
        $result.Reason | Should -Be 'NoHistory'
    }

    It 'without history and a stock above the minimum: orders nothing' {
        $result = Invoke-OrderQuantity @{ AvgPerDay = $null; LeadTimeDays = 2; ReviewDays = 7; MinStock = 24; CurrentStock = 30; PackSize = 24 }

        $result.OrderQuantity | Should -Be 0
        $result.Packs | Should -Be 0
        $result.Reason | Should -Be 'NoHistory'
    }

    It 'treats an omitted AvgPerDay as no history' {
        $result = Invoke-OrderQuantity @{ LeadTimeDays = 2; ReviewDays = 7; MinStock = 24; CurrentStock = 5; PackSize = 24 }

        $result.Reason | Should -Be 'NoHistory'
        $result.OrderQuantity | Should -Be 24
    }

    It 'gives BelowMinimum when the stock is already under the minimum' {
        $result = Invoke-OrderQuantity @{ AvgPerDay = 4; LeadTimeDays = 2; ReviewDays = 7; MinStock = 24; CurrentStock = 10; PackSize = 24 }

        $result.Reason | Should -Be 'BelowMinimum'
        $result.OrderQuantity | Should -Be 72   # needed 50: 3 packs
    }

    It 'rounds a fractional target up to a whole unit' {
        # 2.5 x (1 + 2) = 7.5, so a target of 8.
        $result = Invoke-OrderQuantity @{ AvgPerDay = 2.5; LeadTimeDays = 1; ReviewDays = 2; MinStock = 0; CurrentStock = 0; PackSize = 1 }

        $result.TargetStock | Should -Be 8
        $result.OrderQuantity | Should -Be 8
    }

    It 'with a consumption of 0, keeps only the minimum' {
        $result = Invoke-OrderQuantity @{ AvgPerDay = 0; LeadTimeDays = 2; ReviewDays = 7; MinStock = 24; CurrentStock = 20; PackSize = 6 }

        $result.TargetStock | Should -Be 24
        $result.OrderQuantity | Should -Be 6
        $result.Reason | Should -Be 'BelowMinimum'
    }

    It 'refuses a negative AvgPerDay' {
        { Invoke-OrderQuantity @{ AvgPerDay = -1; LeadTimeDays = 2; ReviewDays = 7; MinStock = 24; CurrentStock = 5; PackSize = 24 } } |
            Should -Throw -ExpectedMessage '*AvgPerDay must be 0 or more*'
    }

    It 'refuses a PackSize of 0' {
        { Invoke-OrderQuantity @{ AvgPerDay = 1; LeadTimeDays = 2; ReviewDays = 7; MinStock = 24; CurrentStock = 5; PackSize = 0 } } |
            Should -Throw
    }
}
