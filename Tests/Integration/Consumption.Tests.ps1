BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

    # Sets the configuration in the module's cache: an endpoint of the
    # cafetaria, or the central host, on the same test database.
    function Set-TestConfig {
        param ([string]$HostRole, [string]$DataPath, [string]$LocationId)
        InModuleScope PSBar -Parameters @{ HostRole = $HostRole; DataPath = $DataPath; LocationId = $LocationId } {
            $config = @{
                HostRole                  = $HostRole
                DataPath                  = $DataPath
                LogPath                   = (Join-Path -Path $DataPath -ChildPath 'logs')
                LogLevel                  = 'Error'
                EventLogSource            = 'PSBar'
                ThrottleLimit             = 5
                ClockSkewThresholdSeconds = 120
                Categories                = @('Bier', 'Water', 'Frisdrank')
                Endpoints                 = @()
                Roles                     = @{
                    Teller  = @('BAR\PSBar-Tellers')
                    Manager = @('BAR\PSBar-Managers')
                    Admin   = @('BAR\PSBar-Admins')
                }
                Mail                      = @{ SmtpServer = 'smtp.bar.lab'; Port = 25; From = 'psbar@bar.lab' }
            }
            if ($HostRole -eq 'Endpoint') {
                $config.LocationName = 'Cafetaria'
                $config.LocationId   = $LocationId
            }
            $script:PSBarConfig = $config
        }
    }
}

Describe 'Get-PSBarConsumption' -Tag 'Integration' {
    BeforeAll {
        Mock -ModuleName PSBar -CommandName Get-PSBarIdentityGroup -MockWith { 'BAR\PSBar-Tellers' }
        Mock -ModuleName PSBar -CommandName Write-PSBarEventLogEntry -MockWith { }
        Mock -ModuleName PSBar -CommandName Write-PSBarLog -MockWith { }

        $dataPath   = Join-Path -Path $TestDrive -ChildPath 'consumption'
        $cafeId     = [guid]::NewGuid().ToString()
        $afd1Id     = [guid]::NewGuid().ToString()
        $products   = @{
            Leffe = [guid]::NewGuid().ToString()
            Spa   = [guid]::NewGuid().ToString()
            Cola  = [guid]::NewGuid().ToString()
        }
        Set-TestConfig -HostRole 'Endpoint' -DataPath $dataPath -LocationId $cafeId
        $null = Initialize-PSBarDatabase -Path (Join-Path -Path $dataPath -ChildPath 'psbar.db')

        # Three counts over a week, at 10:00 UTC, all in the default window of 28 days:
        #   t1 = 8 days ago, t2 = 5 days ago, t3 = 2 days ago (3 days apart).
        #
        #   Cafetaria      t1   delivery (t1 + 1 day)   t2       t3
        #   Leffe Blond    30   24                      40       20     consumed 14, then 20
        #   Spa Blauw      10   -                       15       9      anomaly (-5), then 6
        #   Coca-Cola      12   -                       missing  6      no interval at all
        #
        #   Afdelingsbar   (t1 + 1 day) Leffe 50, (t1 + 5 days) Leffe 30: consumed 20 in 4 days
        $base = [DateTime]::UtcNow.Date.AddDays(-8).AddHours(10)
        InModuleScope PSBar -Parameters @{ CafeId = $cafeId; Afd1Id = $afd1Id; Products = $products; Base = $base } {
            $iso = { param ($time) $time.ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture) }
            $null = Invoke-PSBarQuery -As NonQuery -Query 'INSERT INTO Location (Id, Name, HostName, Active) VALUES (@Id, @Name, @HostName, 1);' `
                -SqlParameters @{ Id = $CafeId; Name = 'Cafetaria'; HostName = 'PSBAR-CAFE' }
            $null = Invoke-PSBarQuery -As NonQuery -Query 'INSERT INTO Location (Id, Name, HostName, Active) VALUES (@Id, @Name, @HostName, 1);' `
                -SqlParameters @{ Id = $Afd1Id; Name = 'Afdelingsbar'; HostName = 'PSBAR-AFD1' }
            foreach ($product in @(
                    @{ Id = $Products.Leffe; Name = 'Leffe Blond 33cl'; Category = 'Bier' },
                    @{ Id = $Products.Spa;   Name = 'Spa Blauw 50cl';   Category = 'Water' },
                    @{ Id = $Products.Cola;  Name = 'Coca-Cola 33cl';   Category = 'Frisdrank' })) {
                $null = Invoke-PSBarQuery -As NonQuery -SqlParameters @{ Id = $product.Id; Name = $product.Name; Category = $product.Category } `
                    -Query "INSERT INTO Product (Id, Name, Category, PackSize, MinStock, Active, UpdatedUtc) VALUES (@Id, @Name, @Category, 24, 0, 1, '2026-11-28T07:00:00Z');"
            }

            $addCount = {
                param ($locationId, $time, $lines)
                $countId = [guid]::NewGuid().ToString()
                $null = Invoke-PSBarQuery -As NonQuery -SqlParameters @{ Id = $countId; LocationId = $locationId; CountedUtc = (& $iso $time) } `
                    -Query "INSERT INTO StockCount (Id, LocationId, CountedUtc, CountedBy) VALUES (@Id, @LocationId, @CountedUtc, 'BAR\teller1');"
                foreach ($productId in $lines.Keys) {
                    $null = Invoke-PSBarQuery -As NonQuery -SqlParameters @{ CountId = $countId; ProductId = $productId; Quantity = $lines[$productId] } `
                        -Query 'INSERT INTO StockCountLine (CountId, ProductId, Quantity) VALUES (@CountId, @ProductId, @Quantity);'
                }
            }
            & $addCount $CafeId $Base @{ ($Products.Leffe) = 30; ($Products.Spa) = 10; ($Products.Cola) = 12 }
            & $addCount $CafeId $Base.AddDays(3) @{ ($Products.Leffe) = 40; ($Products.Spa) = 15 }
            & $addCount $CafeId $Base.AddDays(6) @{ ($Products.Leffe) = 20; ($Products.Spa) = 9; ($Products.Cola) = 6 }
            & $addCount $Afd1Id $Base.AddDays(1) @{ ($Products.Leffe) = 50 }
            & $addCount $Afd1Id $Base.AddDays(5) @{ ($Products.Leffe) = 30 }

            $null = Invoke-PSBarQuery -As NonQuery `
                -Query "INSERT INTO Delivery (Id, LocationId, ProductId, Quantity, DeliveredUtc, RegisteredBy) VALUES (@Id, @LocationId, @ProductId, 24, @DeliveredUtc, 'BAR\manager1');" `
                -SqlParameters @{ Id = [guid]::NewGuid().ToString(); LocationId = $CafeId; ProductId = $Products.Leffe; DeliveredUtc = (& $iso $Base.AddDays(1)) }
        }
    }

    AfterAll {
        # Release SQLite file handles before Pester deletes TestDrive (see Database.Tests.ps1).
        [GC]::Collect()
        [GC]::WaitForPendingFinalizers()
        [GC]::Collect()
    }

    Context 'On an endpoint' {
        BeforeAll {
            Set-TestConfig -HostRole 'Endpoint' -DataPath $dataPath -LocationId $cafeId
        }

        It 'returns one object per product, with the average without the anomalies' {
            $results = @(Get-PSBarConsumption)

            $results.Count | Should -Be 2
            $results[0].PSObject.TypeNames | Should -Contain 'PSBar.Consumption'

            $leffe = $results | Where-Object { $_.Product -eq 'Leffe Blond 33cl' }
            $leffe.Location | Should -Be 'Cafetaria'
            $leffe.Intervals | Should -Be 2
            $leffe.AnomalyCount | Should -Be 0
            $leffe.TotalConsumed | Should -Be 34
            $leffe.DaysCovered | Should -Be 6
            $leffe.AvgPerDay | Should -Be 5.67

            $spa = $results | Where-Object { $_.Product -eq 'Spa Blauw 50cl' }
            $spa.Intervals | Should -Be 2
            $spa.AnomalyCount | Should -Be 1
            $spa.TotalConsumed | Should -Be 6
            $spa.DaysCovered | Should -Be 3
            $spa.AvgPerDay | Should -Be 2
        }

        It 'gives nothing, not 0, for a product that is missing in a count' {
            $results = @(Get-PSBarConsumption)

            @($results | Where-Object { $_.Product -eq 'Coca-Cola 33cl' }).Count | Should -Be 0
        }

        It 'returns one object per interval with -Detailed' {
            $results = @(Get-PSBarConsumption -Detailed)

            $results.Count | Should -Be 4
            $results[0].PSObject.TypeNames | Should -Contain 'PSBar.ConsumptionInterval'

            $leffe = @($results | Where-Object { $_.Product -eq 'Leffe Blond 33cl' })
            $leffe[0].Consumed | Should -Be 14
            $leffe[0].Days | Should -Be 3
            $leffe[0].PerDay | Should -Be 4.67
            $leffe[1].Consumed | Should -Be 20
            $leffe[1].PerDay | Should -Be 6.67

            $anomaly = @($results | Where-Object { $_.IsAnomaly })
            $anomaly.Count | Should -Be 1
            $anomaly[0].Product | Should -Be 'Spa Blauw 50cl'
            $anomaly[0].Consumed | Should -Be -5
            $anomaly[0].PerDay | Should -BeNullOrEmpty
        }

        It 'logs an anomaly as a Warning with the product, the location and the interval' {
            $null = Get-PSBarConsumption

            Should -Invoke -ModuleName PSBar -CommandName Write-PSBarLog -Times 1 -Exactly -ParameterFilter {
                ($Level -eq 'Warning') -and ($Message -like "*'Spa Blauw 50cl'*'Cafetaria'*interval *T10:00:00Z to *T10:00:00Z*")
            }
        }

        It 'filters on the product name with wildcards' {
            $results = @(Get-PSBarConsumption -Product '*leffe*')

            $results.Count | Should -Be 1
            $results[0].Product | Should -Be 'Leffe Blond 33cl'
        }

        It 'warns when no product matches' {
            $results = @(Get-PSBarConsumption -Product 'Duvel*' -WarningVariable warnings -WarningAction SilentlyContinue)

            $results.Count | Should -Be 0
            $warnings | Should -BeLike '*Duvel*'
        }

        It 'uses only the counts in the window of -Days' {
            # 7 days back: the count of 8 days ago falls out, one interval is left.
            $results = @(Get-PSBarConsumption -Days 7)

            $results.Count | Should -Be 2
            $leffe = $results | Where-Object { $_.Product -eq 'Leffe Blond 33cl' }
            $leffe.Intervals | Should -Be 1
            $leffe.TotalConsumed | Should -Be 20
            $spa = $results | Where-Object { $_.Product -eq 'Spa Blauw 50cl' }
            $spa.AnomalyCount | Should -Be 0
            $spa.AvgPerDay | Should -Be 2
        }

        It 'refuses -Location on an endpoint' {
            { Get-PSBarConsumption -Location 'Afdelingsbar' } | Should -Throw -ExpectedMessage '*-Location can only be used on the central host*'
        }
    }

    Context 'On the central host' {
        BeforeAll {
            Set-TestConfig -HostRole 'Central' -DataPath $dataPath
        }

        It 'returns every location without -Location' {
            $results = @(Get-PSBarConsumption -Product 'Leffe*')

            $results.Count | Should -Be 2
            ($results | Where-Object { $_.Location -eq 'Cafetaria' }).TotalConsumed | Should -Be 34
            $afd1 = $results | Where-Object { $_.Location -eq 'Afdelingsbar' }
            $afd1.TotalConsumed | Should -Be 20
            $afd1.DaysCovered | Should -Be 4
            $afd1.AvgPerDay | Should -Be 5
        }

        It 'returns only the location in -Location' {
            $results = @(Get-PSBarConsumption -Location 'Afdelingsbar')

            $results.Count | Should -Be 1
            $results[0].Location | Should -Be 'Afdelingsbar'
        }

        It 'accepts several locations with wildcards' {
            $results = @(Get-PSBarConsumption -Location 'Caf*', 'Afd*' -Product 'Leffe*')

            @($results | ForEach-Object { $_.Location } | Sort-Object) -join ',' | Should -Be 'Afdelingsbar,Cafetaria'
        }

        It 'warns when no location matches' {
            $results = @(Get-PSBarConsumption -Location 'Kantine' -WarningVariable warnings -WarningAction SilentlyContinue)

            $results.Count | Should -Be 0
            $warnings | Should -BeLike '*Kantine*'
        }
    }
}
