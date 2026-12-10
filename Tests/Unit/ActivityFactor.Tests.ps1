BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force
}

Describe 'Measure-PSBarActivityFactor' {
    It 'gives factor 3 for 4 per day normally and 12 per day at the party' {
        InModuleScope PSBar {
            $measured = Measure-PSBarActivityFactor -ActivityPerDay 12 -NormalPerDay 4, 4, 4

            $measured.Factor | Should -Be 3
            $measured.NormalPerDay | Should -Be 4
            $measured.ActivityPerDay | Should -Be 12
            $measured.NormalIntervals | Should -Be 3
            $measured.ActivityIntervals | Should -Be 1
        }
    }

    It 'uses the averages of the intervals' {
        InModuleScope PSBar {
            # Normal: average 4. Party: average 10.
            (Measure-PSBarActivityFactor -ActivityPerDay 8, 12 -NormalPerDay 3, 4, 5).Factor | Should -Be 2.5
        }
    }

    It 'gives no measurement with fewer than 3 normal intervals' {
        InModuleScope PSBar {
            Measure-PSBarActivityFactor -ActivityPerDay 12 -NormalPerDay 4, 4 | Should -BeNullOrEmpty
        }
    }

    It 'gives no measurement without an activity interval, or when the normal consumption is 0' {
        InModuleScope PSBar {
            Measure-PSBarActivityFactor -ActivityPerDay @() -NormalPerDay 4, 4, 4 | Should -BeNullOrEmpty
            Measure-PSBarActivityFactor -ActivityPerDay 5 -NormalPerDay 0, 0, 0 | Should -BeNullOrEmpty
        }
    }

    It 'gives no measurement, not factor 0, when nothing was sold during the activity' {
        InModuleScope PSBar {
            # A category that sells about one unit a day: 0 on the party day by chance.
            Measure-PSBarActivityFactor -ActivityPerDay 0 -NormalPerDay 1, 0, 2 | Should -BeNullOrEmpty
            # So little that the factor rounds to 0 (4 decimals).
            Measure-PSBarActivityFactor -ActivityPerDay 0.00001 -NormalPerDay 1000, 1000, 1000 | Should -BeNullOrEmpty
        }
    }
}

Describe 'Update-PSBarSmoothedFactor' {
    It 'gives 2.3 for old factor 2, measurement 3 and alpha 0.3' {
        InModuleScope PSBar {
            Update-PSBarSmoothedFactor -Measured 3 -OldFactor 2 -LearningRate 0.3 | Should -Be 2.3
        }
    }

    It 'uses alpha 0.3 by default' {
        InModuleScope PSBar {
            Update-PSBarSmoothedFactor -Measured 3 -OldFactor 2 | Should -Be 2.3
        }
    }

    It 'takes the measurement over when there is no old factor' {
        InModuleScope PSBar {
            Update-PSBarSmoothedFactor -Measured 3 -OldFactor $null | Should -Be 3
        }
    }

    It 'refuses an alpha of 0 or above 1, and a measurement of 0' {
        InModuleScope PSBar {
            { Update-PSBarSmoothedFactor -Measured 3 -OldFactor 2 -LearningRate 0 } | Should -Throw
            { Update-PSBarSmoothedFactor -Measured 3 -OldFactor 2 -LearningRate 1.5 } | Should -Throw
            { Update-PSBarSmoothedFactor -Measured 0 -OldFactor 2 } | Should -Throw
        }
    }
}

Describe 'Update-PSBarActivityFactor' {
    BeforeEach {
        # A party of one whole day, ten days ago, at one location; before it,
        # daily counts. The dates are relative to now, so the test does not
        # depend on the day it runs.
        $culture  = [Globalization.CultureInfo]::InvariantCulture
        $partyDay = [DateTime]::UtcNow.Date.AddDays(-10)
        $iso = { param ($moment) $moment.ToString('yyyy-MM-ddTHH:mm:ssZ', $culture) }
        $party = [PSCustomObject]@{
            Id = 'a1'; Name = 'Kerstfeest'; ActivityTypeId = 't1'; TypeName = 'Feest'; LocationId = 'l1'
            StartUtc = (& $iso $partyDay); EndUtc = (& $iso $partyDay.AddDays(1))
        }
        # One interval of 24 hours, for product p1 (category Bier) at location l1.
        $newInterval = {
            param ([datetime]$From, [int]$Consumed)
            [PSCustomObject]@{
                PSTypeName = 'PSBar.ConsumptionInterval'; LocationId = 'l1'; ProductId = 'p1'
                FromUtc = (& $iso $From); ToUtc = (& $iso $From.AddDays(1)); Days = 1
                Consumed = $Consumed; PerDay = $Consumed; IsAnomaly = $false
            }
        }
        # 4 per day on the four days before the party, 12 per day on the party day.
        $script:intervals = @(
            (& $newInterval $partyDay.AddDays(-4) 4), (& $newInterval $partyDay.AddDays(-3) 4),
            (& $newInterval $partyDay.AddDays(-2) 4), (& $newInterval $partyDay.AddDays(-1) 4),
            (& $newInterval $partyDay 12)
        )
        $script:oldFactors = @([PSCustomObject]@{ ActivityTypeId = 't1'; Category = 'Bier'; Factor = 2.0; SampleCount = 4 })

        Mock -ModuleName PSBar -CommandName Assert-PSBarHostRole -MockWith { }
        Mock -ModuleName PSBar -CommandName Assert-PSBarPermission -MockWith { }
        Mock -ModuleName PSBar -CommandName Write-PSBarLog -MockWith { }
        Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith { @{ ActivityLearningRate = 0.3 } }
        Mock -ModuleName PSBar -CommandName Get-PSBarConsumption -MockWith { $script:intervals }
        Mock -ModuleName PSBar -CommandName Invoke-PSBarTransaction -MockWith { & $ScriptBlock 'connection' }
        # Writes: one row changed, so UPDATE is enough and no INSERT follows.
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -MockWith { 1 }
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -like '*FactorProcessedUtc IS NULL*' } -MockWith { $party }
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -eq 'SELECT LocationId, StartUtc, EndUtc FROM Activity;' } -MockWith {
            [PSCustomObject]@{ LocationId = $party.LocationId; StartUtc = $party.StartUtc; EndUtc = $party.EndUtc }
        }
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -eq 'SELECT Id, Category FROM Product;' } -MockWith {
            [PSCustomObject]@{ Id = 'p1'; Category = 'Bier' }
        }
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -like '*FROM ActivityFactor;' } -MockWith { $script:oldFactors }
    }

    It 'measures factor 3 and smooths it with the old factor 2 into 2.3' {
        $result = @(Update-PSBarActivityFactor)

        $result.Count | Should -Be 1
        $result[0].PSObject.TypeNames | Should -Contain 'PSBar.ActivityFactorUpdate'
        $result[0].Category | Should -Be 'Bier'
        $result[0].Status | Should -Be 'Updated'
        $result[0].Measured | Should -Be 3
        $result[0].OldFactor | Should -Be 2
        $result[0].NewFactor | Should -Be 2.3
        $result[0].SampleCount | Should -Be 5
        $result[0].NormalIntervals | Should -Be 4
        $result[0].ActivityIntervals | Should -Be 1
    }

    It 'writes the new factor and marks the activity as used, in one transaction' {
        $null = Update-PSBarActivityFactor

        Should -Invoke -ModuleName PSBar -CommandName Invoke-PSBarTransaction -Times 1 -Exactly
        Should -Invoke -ModuleName PSBar -CommandName Invoke-PSBarQuery -Times 1 -Exactly -ParameterFilter {
            ($Query -like 'UPDATE ActivityFactor*') -and ($SqlParameters.Factor -eq 2.3) -and ($SqlParameters.SampleCount -eq 5) -and
            ($SqlParameters.TypeId -eq 't1') -and ($SqlParameters.Category -eq 'Bier')
        }
        Should -Invoke -ModuleName PSBar -CommandName Invoke-PSBarQuery -Times 1 -Exactly -ParameterFilter {
            ($Query -like 'UPDATE Activity SET FactorProcessedUtc*') -and ($SqlParameters.Id -eq 'a1')
        }
    }

    It 'takes the measurement over when there is no old factor, and inserts the row' {
        $script:oldFactors = @()
        # No row to update, so the INSERT follows.
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -like 'UPDATE ActivityFactor*' } -MockWith { 0 }

        $result = @(Update-PSBarActivityFactor)

        $result[0].NewFactor | Should -Be 3
        $result[0].SampleCount | Should -Be 1
        Should -Invoke -ModuleName PSBar -CommandName Invoke-PSBarQuery -Times 1 -Exactly -ParameterFilter {
            ($Query -like 'INSERT INTO ActivityFactor*') -and ($SqlParameters.Factor -eq 3)
        }
    }

    It 'uses ActivityLearningRate from the configuration' {
        Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith { @{ ActivityLearningRate = 0.5 } }

        (@(Update-PSBarActivityFactor))[0].NewFactor | Should -Be 2.5
    }

    It 'gives no measurement with too few normal intervals: the old factor stays and the activity is tried again later' {
        # Only two normal days before the party.
        $script:intervals = @($script:intervals[2], $script:intervals[3], $script:intervals[4])

        $result = @(Update-PSBarActivityFactor)

        $result.Count | Should -Be 1
        $result[0].Status | Should -Be 'NoMeasurement'
        Should -Invoke -ModuleName PSBar -CommandName Invoke-PSBarQuery -Times 0 -Exactly -ParameterFilter { $Query -like '*ActivityFactor SET*' -or $Query -like 'INSERT INTO ActivityFactor*' }
        Should -Invoke -ModuleName PSBar -CommandName Invoke-PSBarQuery -Times 0 -Exactly -ParameterFilter { $Query -like 'UPDATE Activity SET FactorProcessedUtc*' }
    }

    It 'skips a category with no sales during the activity and still learns the other categories' {
        # Category Wijn (product p2) sells about one a day, and nothing on the party day.
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -eq 'SELECT Id, Category FROM Product;' } -MockWith {
            [PSCustomObject]@{ Id = 'p1'; Category = 'Bier' }
            [PSCustomObject]@{ Id = 'p2'; Category = 'Wijn' }
        }
        $wine = foreach ($offset in -4, -3, -2, -1, 0) {
            $item = & $newInterval $partyDay.AddDays($offset) 1
            $item.ProductId = 'p2'
            if ($offset -eq 0) { $item.Consumed = 0; $item.PerDay = 0 }
            $item
        }
        $script:intervals = @($script:intervals) + @($wine)

        $result = @(Update-PSBarActivityFactor)

        $result.Count | Should -Be 1
        $result[0].Category | Should -Be 'Bier'
        $result[0].NewFactor | Should -Be 2.3
        Should -Invoke -ModuleName PSBar -CommandName Invoke-PSBarQuery -Times 0 -Exactly -ParameterFilter {
            ($Query -like '*INTO ActivityFactor*' -or $Query -like 'UPDATE ActivityFactor*') -and ($SqlParameters.Category -eq 'Wijn')
        }
    }

    It 'leaves out an interval that the activity covers for less than half, and an anomaly' {
        # The party interval becomes an anomaly: no activity interval is left.
        $script:intervals[4].IsAnomaly = $true

        (@(Update-PSBarActivityFactor))[0].Status | Should -Be 'NoMeasurement'
    }

    It 'writes nothing under -WhatIf, but shows what it would learn' {
        $result = @(Update-PSBarActivityFactor -WhatIf)

        $result[0].NewFactor | Should -Be 2.3
        Should -Invoke -ModuleName PSBar -CommandName Invoke-PSBarTransaction -Times 0 -Exactly
    }

    It 'does nothing when no activity is over' {
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -like '*FactorProcessedUtc IS NULL*' } -MockWith { }

        @(Update-PSBarActivityFactor).Count | Should -Be 0
        Should -Invoke -ModuleName PSBar -CommandName Get-PSBarConsumption -Times 0 -Exactly
    }
}
