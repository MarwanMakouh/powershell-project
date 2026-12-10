BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force
}

Describe 'Measure-PSBarExpectedConsumption' {
    It 'gives 44 instead of 36 for 4 per day over 9 days with one party of factor 3' {
        InModuleScope PSBar {
            Measure-PSBarExpectedConsumption -AvgPerDay 4 -DayFactor 1, 1, 1, 1, 3, 1, 1, 1, 1 | Should -Be 44
            Measure-PSBarExpectedConsumption -AvgPerDay 4 -DayFactor 1, 1, 1, 1, 1, 1, 1, 1, 1 | Should -Be 36
        }
    }
}

Describe 'Get-PSBarActivityDayFactor' {
    BeforeAll {
        $start = [DateTime]::new(2027, 3, 1, 8, 0, 0, [DateTimeKind]::Utc)
        # A party of four hours on day 5 at location l1, type t1 with DefaultFactor 3.
        $party = [PSCustomObject]@{
            Name = 'Kerstfeest'; ActivityTypeId = 't1'; LocationId = 'l1'; DefaultFactor = 3.0
            StartUtc = $start.AddDays(4).AddHours(6); EndUtc = $start.AddDays(4).AddHours(10)
        }
    }

    It 'gives factor 3 on the day of the party and 1 on the other days' {
        $days = InModuleScope PSBar -Parameters @{ Party = $party; Start = $start } {
            @(Get-PSBarActivityDayFactor -Activity @($Party) -LearnedFactor @{} -LocationId 'l1' -Category 'Bier' -StartUtc $Start -Days 9)
        }

        $days.Count | Should -Be 9
        ($days | ForEach-Object { $_.Factor }) -join ',' | Should -Be '1,1,1,1,3,1,1,1,1'
        ($days[4].Activities -join ',') | Should -Be 'Kerstfeest'
        @($days[0].Activities).Count | Should -Be 0
    }

    It 'uses the learned factor of the type and category instead of the default factor' {
        $days = InModuleScope PSBar -Parameters @{ Party = $party; Start = $start } {
            @(Get-PSBarActivityDayFactor -Activity @($Party) -LearnedFactor @{ 't1|Bier' = 2.4; 't1|Chips' = 1.2 } -LocationId 'l1' -Category 'Bier' -StartUtc $Start -Days 9)
        }

        $days[4].Factor | Should -Be 2.4
    }

    It 'takes the highest factor when two activities fall on the same day' {
        $sportsDay = [PSCustomObject]@{
            Name = 'Sportdag'; ActivityTypeId = 't2'; LocationId = $null; DefaultFactor = 1.4
            StartUtc = $start.AddDays(4); EndUtc = $start.AddDays(5)
        }
        $days = InModuleScope PSBar -Parameters @{ Party = $party; Sports = $sportsDay; Start = $start } {
            @(Get-PSBarActivityDayFactor -Activity @($Sports, $Party) -LearnedFactor @{} -LocationId 'l1' -Category 'Bier' -StartUtc $Start -Days 9)
        }

        $days[4].Factor | Should -Be 3
        @($days[4].Activities).Count | Should -Be 2
    }

    It 'ignores an activity of another location, and counts one for all locations' {
        $elsewhere = [PSCustomObject]@{
            Name = 'Feest elders'; ActivityTypeId = 't1'; LocationId = 'l2'; DefaultFactor = 3.0
            StartUtc = $start.AddDays(1); EndUtc = $start.AddDays(1).AddHours(3)
        }
        $everywhere = [PSCustomObject]@{
            Name = 'Receptie'; ActivityTypeId = 't1'; LocationId = $null; DefaultFactor = 2.0
            StartUtc = $start.AddDays(2); EndUtc = $start.AddDays(2).AddHours(3)
        }
        $days = InModuleScope PSBar -Parameters @{ Elsewhere = $elsewhere; Everywhere = $everywhere; Start = $start } {
            @(Get-PSBarActivityDayFactor -Activity @($Elsewhere, $Everywhere) -LearnedFactor @{} -LocationId 'l1' -Category 'Bier' -StartUtc $Start -Days 4)
        }

        ($days | ForEach-Object { $_.Factor }) -join ',' | Should -Be '1,1,2,1'
    }
}

Describe 'Measure-PSBarOrderQuantity with ExpectedConsumption' {
    It 'orders for 44 instead of 36, and gives Reason Activity when that is more packs' {
        InModuleScope PSBar {
            $without = Measure-PSBarOrderQuantity -AvgPerDay 4 -LeadTimeDays 2 -ReviewDays 7 -MinStock 0 -CurrentStock 30 -PackSize 6
            $with    = Measure-PSBarOrderQuantity -AvgPerDay 4 -ExpectedConsumption 44 -LeadTimeDays 2 -ReviewDays 7 -MinStock 0 -CurrentStock 30 -PackSize 6

            $without.TargetStock | Should -Be 36
            $without.Packs | Should -Be 1
            $without.Reason | Should -Be 'Consumption'
            $with.TargetStock | Should -Be 44
            $with.Needed | Should -Be 14
            $with.Packs | Should -Be 3
            $with.Reason | Should -Be 'Activity'
        }
    }

    It 'keeps Reason Consumption when the activity does not change the number of packs' {
        InModuleScope PSBar {
            $with = Measure-PSBarOrderQuantity -AvgPerDay 4 -ExpectedConsumption 44 -LeadTimeDays 2 -ReviewDays 7 -MinStock 0 -CurrentStock 30 -PackSize 24

            $with.Packs | Should -Be 1
            $with.Reason | Should -Be 'Consumption'
        }
    }

    It 'keeps Reason BelowMinimum, the more urgent reason' {
        InModuleScope PSBar {
            (Measure-PSBarOrderQuantity -AvgPerDay 4 -ExpectedConsumption 44 -LeadTimeDays 2 -ReviewDays 7 -MinStock 24 -CurrentStock 10 -PackSize 6).Reason |
                Should -Be 'BelowMinimum'
        }
    }

    It 'works as before without ExpectedConsumption' {
        InModuleScope PSBar {
            $result = Measure-PSBarOrderQuantity -AvgPerDay 4 -LeadTimeDays 2 -ReviewDays 7 -MinStock 24 -CurrentStock 30 -PackSize 24
            $result.TargetStock | Should -Be 60
            $result.OrderQuantity | Should -Be 48
            $result.Reason | Should -Be 'Consumption'
        }
    }
}

Describe 'Get-PSBarForecast' {
    BeforeEach {
        $culture = [Globalization.CultureInfo]::InvariantCulture
        # A party of four hours, starting 4 days and 6 hours from now: well
        # inside day 5 of the period, whatever the time the test runs.
        $partyStart = [DateTime]::UtcNow.AddDays(4.25)

        Mock -ModuleName PSBar -CommandName Assert-PSBarHostRole -MockWith { }
        Mock -ModuleName PSBar -CommandName Assert-PSBarPermission -MockWith { }
        Mock -ModuleName PSBar -CommandName Get-PSBarConsumption -MockWith {
            [PSCustomObject]@{ Location = 'Cafetaria'; Product = 'Leffe Blond 33cl'; LocationId = 'l1'; ProductId = 'p1'; AvgPerDay = 4 }
        }
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -like '*FROM Product p*' } -MockWith {
            [PSCustomObject]@{ Id = 'p1'; Category = 'Bier'; LeadTimeDays = 2; ReviewDays = 7 }
        }
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -like '*FROM Activity a*' } -MockWith {
            [PSCustomObject]@{
                Name = 'Kerstfeest'; ActivityTypeId = 't1'; LocationId = 'l1'; DefaultFactor = 3.0
                StartUtc = $partyStart.ToString('yyyy-MM-ddTHH:mm:ssZ', $culture); EndUtc = $partyStart.AddHours(4).ToString('yyyy-MM-ddTHH:mm:ssZ', $culture)
            }
        }
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -like '*FROM ActivityFactor;' } -MockWith { }
    }

    It 'expects 44 instead of 36 over the order period of 9 days, with the party' {
        $forecast = @(Get-PSBarForecast)

        $forecast.Count | Should -Be 1
        $forecast[0].PSObject.TypeNames | Should -Contain 'PSBar.Forecast'
        $forecast[0].Days | Should -Be 9
        $forecast[0].WithoutActivities | Should -Be 36
        $forecast[0].ExpectedConsumption | Should -Be 44
        ($forecast[0].PlannedActivities -join ',') | Should -Be 'Kerstfeest'
        $forecast[0].Category | Should -Be 'Bier'
    }

    It 'gives one object per day with -Detailed' {
        $days = @(Get-PSBarForecast -Detailed)

        $days.Count | Should -Be 9
        @($days | Where-Object { $_.Factor -eq 3 }).Count | Should -Be 1
        ($days | Measure-Object -Property Expected -Sum).Sum | Should -Be 44
    }

    It 'uses -Days instead of the order period' {
        (@(Get-PSBarForecast -Days 3))[0].ExpectedConsumption | Should -Be 12
    }

    It 'forecasts without activities, with a warning, when the activity tables are missing' {
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -like '*FROM Activity a*' } -MockWith { throw 'no such table: Activity' }

        $forecast = @(Get-PSBarForecast -WarningVariable warnings -WarningAction SilentlyContinue)

        $forecast[0].ExpectedConsumption | Should -Be 36
        @($forecast[0].PlannedActivities).Count | Should -Be 0
        "$warnings" | Should -BeLike '*No activities used*Initialize-PSBarDatabase*'
    }
}

Describe 'Get-PSBarOrderProposal with a planned activity' {
    BeforeEach {
        Mock -ModuleName PSBar -CommandName Assert-PSBarHostRole -MockWith { }
        Mock -ModuleName PSBar -CommandName Assert-PSBarPermission -MockWith { }
        Mock -ModuleName PSBar -CommandName Write-PSBarLog -MockWith { }
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -like '*FROM Location*' } -MockWith {
            [PSCustomObject]@{ Id = 'l1'; Name = 'Cafetaria' }
        }
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -like '*FROM Product p*' } -MockWith {
            [PSCustomObject]@{
                Id = 'p1'; Name = 'Leffe Blond 33cl'; PackSize = 6; MinStock = 0; SupplierId = 's1'
                SupplierName = 'Brouwerij Het Anker'; SupplierEmail = 'orders@hetanker.be'; LeadTimeDays = 2; ReviewDays = 7
            }
        }
        Mock -ModuleName PSBar -CommandName Get-PSBarStock -MockWith {
            [PSCustomObject]@{ Location = 'Cafetaria'; ProductId = 'p1'; CurrentStock = 30 }
        }
        $script:planned = @('Kerstfeest')
        Mock -ModuleName PSBar -CommandName Get-PSBarForecast -MockWith {
            $expected = 36.0
            if (@($script:planned).Count -gt 0) { $expected = 44.0 }
            [PSCustomObject]@{
                PSTypeName = 'PSBar.Forecast'; Location = 'Cafetaria'; Product = 'Leffe Blond 33cl'; LocationId = 'l1'; ProductId = 'p1'
                AvgPerDay = 4; Days = 9; ExpectedConsumption = $expected; WithoutActivities = 36; PlannedActivities = $script:planned
            }
        }
    }

    It 'orders more for the party, with Reason Activity and the name of the activity' {
        $line = @(Get-PSBarOrderProposal)[0]

        $line.TargetStock | Should -Be 44
        $line.OrderQuantity | Should -Be 18
        $line.Reason | Should -Be 'Activity'
        $line.PlannedActivities | Should -Be 'Kerstfeest'
        $line.ExpectedConsumption | Should -Be 44
    }

    It 'gives the proposal of version 1.0.0 without planned activities' {
        $script:planned = @()

        $line = @(Get-PSBarOrderProposal)[0]

        $line.TargetStock | Should -Be 36
        $line.OrderQuantity | Should -Be 6
        $line.Reason | Should -Be 'Consumption'
        $line.PlannedActivities | Should -Be ''
        $line.ExpectedConsumption | Should -BeNullOrEmpty
    }
}
