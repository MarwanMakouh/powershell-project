BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force
}

# Measure-PSBarConsumptionInterval is private, so every test runs inside the
# module. It is a pure function: no mocks, no database.
Describe 'Measure-PSBarConsumptionInterval' {
    BeforeAll {
        # The first count of every test: 1 December 2026, 10:00 UTC.
        $first = [DateTime]::new(2026, 12, 1, 10, 0, 0, [DateTimeKind]::Utc)
    }

    It 'count 30, delivery 24, count 40 two days later: consumed 14, 7 per day' {
        $result = InModuleScope PSBar -Parameters @{ First = $first } {
            $delivery = [PSCustomObject]@{ Quantity = 24; DeliveredUtc = $First.AddDays(1) }
            Measure-PSBarConsumptionInterval -PreviousQuantity 30 -PreviousUtc $First -CurrentQuantity 40 -CurrentUtc $First.AddDays(2) -Delivery $delivery
        }

        $result.Consumed | Should -Be 14
        $result.Days | Should -Be 2
        $result.PerDay | Should -Be 7
        $result.IsAnomaly | Should -BeFalse
        $result.FromUtc | Should -Be '2026-12-01T10:00:00Z'
        $result.ToUtc | Should -Be '2026-12-03T10:00:00Z'
    }

    It 'count 10, no delivery, count 15: an anomaly without PerDay' {
        $result = InModuleScope PSBar -Parameters @{ First = $first } {
            Measure-PSBarConsumptionInterval -PreviousQuantity 10 -PreviousUtc $First -CurrentQuantity 15 -CurrentUtc $First.AddDays(1)
        }

        $result.IsAnomaly | Should -BeTrue
        $result.Consumed | Should -Be -5
        $result.PerDay | Should -BeNullOrEmpty
    }

    It 'counts a delivery at exactly the time of the second count' {
        $result = InModuleScope PSBar -Parameters @{ First = $first } {
            $second   = $First.AddDays(2)
            $delivery = [PSCustomObject]@{ Quantity = 24; DeliveredUtc = $second }
            Measure-PSBarConsumptionInterval -PreviousQuantity 30 -PreviousUtc $First -CurrentQuantity 40 -CurrentUtc $second -Delivery $delivery
        }

        $result.Consumed | Should -Be 14
        $result.IsAnomaly | Should -BeFalse
    }

    It 'does not count a delivery before the first count' {
        $result = InModuleScope PSBar -Parameters @{ First = $first } {
            $delivery = [PSCustomObject]@{ Quantity = 24; DeliveredUtc = $First.AddHours(-1) }
            Measure-PSBarConsumptionInterval -PreviousQuantity 30 -PreviousUtc $First -CurrentQuantity 20 -CurrentUtc $First.AddDays(2) -Delivery $delivery
        }

        $result.Consumed | Should -Be 10
        $result.PerDay | Should -Be 5
    }

    It 'does not count a delivery at exactly the time of the first count: it was counted then' {
        $result = InModuleScope PSBar -Parameters @{ First = $first } {
            $delivery = [PSCustomObject]@{ Quantity = 24; DeliveredUtc = $First }
            Measure-PSBarConsumptionInterval -PreviousQuantity 30 -PreviousUtc $First -CurrentQuantity 20 -CurrentUtc $First.AddDays(2) -Delivery $delivery
        }

        $result.Consumed | Should -Be 10
    }

    It 'does not count a delivery after the second count' {
        $result = InModuleScope PSBar -Parameters @{ First = $first } {
            $delivery = [PSCustomObject]@{ Quantity = 24; DeliveredUtc = $First.AddDays(2).AddSeconds(1) }
            Measure-PSBarConsumptionInterval -PreviousQuantity 30 -PreviousUtc $First -CurrentQuantity 20 -CurrentUtc $First.AddDays(2) -Delivery $delivery
        }

        $result.Consumed | Should -Be 10
    }

    It 'adds up several deliveries in the interval' {
        $result = InModuleScope PSBar -Parameters @{ First = $first } {
            $deliveries = @(
                [PSCustomObject]@{ Quantity = 24; DeliveredUtc = $First.AddHours(6) }
                [PSCustomObject]@{ Quantity = 12; DeliveredUtc = $First.AddDays(3) }
            )
            Measure-PSBarConsumptionInterval -PreviousQuantity 10 -PreviousUtc $First -CurrentQuantity 4 -CurrentUtc $First.AddDays(4) -Delivery $deliveries
        }

        $result.Consumed | Should -Be 42
        $result.PerDay | Should -Be 10.5
    }

    It 'reads a delivery time given as ISO 8601 text as UTC' {
        $result = InModuleScope PSBar -Parameters @{ First = $first } {
            $delivery = [PSCustomObject]@{ Quantity = 24; DeliveredUtc = '2026-12-02T10:00:00Z' }
            Measure-PSBarConsumptionInterval -PreviousQuantity 30 -PreviousUtc $First -CurrentQuantity 40 -CurrentUtc $First.AddDays(2) -Delivery $delivery
        }

        $result.Consumed | Should -Be 14
    }

    It 'gives no anomaly for a consumption of 0' {
        $result = InModuleScope PSBar -Parameters @{ First = $first } {
            Measure-PSBarConsumptionInterval -PreviousQuantity 12 -PreviousUtc $First -CurrentQuantity 12 -CurrentUtc $First.AddDays(1)
        }

        $result.Consumed | Should -Be 0
        $result.PerDay | Should -Be 0
        $result.IsAnomaly | Should -BeFalse
    }

    It 'gives no interval for counts less than 1 hour apart' {
        $result = InModuleScope PSBar -Parameters @{ First = $first } {
            Measure-PSBarConsumptionInterval -PreviousQuantity 30 -PreviousUtc $First -CurrentQuantity 20 -CurrentUtc $First.AddMinutes(59)
        }

        $result | Should -BeNullOrEmpty
    }

    It 'gives an interval for counts exactly 1 hour apart' {
        $result = InModuleScope PSBar -Parameters @{ First = $first } {
            Measure-PSBarConsumptionInterval -PreviousQuantity 30 -PreviousUtc $First -CurrentQuantity 29 -CurrentUtc $First.AddHours(1)
        }

        $result.Consumed | Should -Be 1
        $result.PerDay | Should -Be 24
    }

    It 'gives no interval when the second count is not after the first' {
        $result = InModuleScope PSBar -Parameters @{ First = $first } {
            Measure-PSBarConsumptionInterval -PreviousQuantity 30 -PreviousUtc $First -CurrentQuantity 20 -CurrentUtc $First.AddDays(-1)
        }

        $result | Should -BeNullOrEmpty
    }

    It 'converts a local time to UTC first' {
        $result = InModuleScope PSBar -Parameters @{ First = $first } {
            Measure-PSBarConsumptionInterval -PreviousQuantity 30 -PreviousUtc $First.ToLocalTime() -CurrentQuantity 20 -CurrentUtc $First.AddDays(1)
        }

        $result.FromUtc | Should -Be '2026-12-01T10:00:00Z'
        $result.Days | Should -Be 1
    }

    It 'refuses a delivery with an invalid quantity' {
        {
            InModuleScope PSBar -Parameters @{ First = $first } {
                $delivery = [PSCustomObject]@{ Quantity = 'two'; DeliveredUtc = $First.AddHours(2) }
                Measure-PSBarConsumptionInterval -PreviousQuantity 30 -PreviousUtc $First -CurrentQuantity 20 -CurrentUtc $First.AddDays(1) -Delivery $delivery
            }
        } | Should -Throw -ExpectedMessage "*Invalid delivery quantity 'two'*"
    }
}
