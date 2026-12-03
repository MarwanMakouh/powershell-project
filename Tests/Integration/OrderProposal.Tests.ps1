BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

    # Sets the configuration of a central host (or an endpoint) in the module's cache.
    function Set-TestConfig {
        param ([string]$HostRole, [string]$DataPath)
        InModuleScope PSBar -Parameters @{ HostRole = $HostRole; DataPath = $DataPath } {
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
                $config.LocationId   = [guid]::NewGuid().ToString()
            }
            $script:PSBarConfig = $config
        }
    }
}

Describe 'Get-PSBarOrderProposal' -Tag 'Integration' {
    BeforeAll {
        Mock -ModuleName PSBar -CommandName Get-PSBarIdentityGroup -MockWith { 'BAR\PSBar-Managers' }
        Mock -ModuleName PSBar -CommandName Write-PSBarEventLogEntry -MockWith { }
        Mock -ModuleName PSBar -CommandName Write-PSBarLog -MockWith { }

        $dataPath = Join-Path -Path $TestDrive -ChildPath 'orders'
        Set-TestConfig -HostRole 'Central' -DataPath $dataPath
        $null = Initialize-PSBarDatabase -Path (Join-Path -Path $dataPath -ChildPath 'psbar.db')

        # Two suppliers, two locations, four products (one inactive).
        #
        #   Brouwerij Test  lead 2, review 7   Leffe Blond (pack 24, min 24), Duvel (inactive)
        #   Drankcentrale   lead 1, review 3   Spa Blauw (pack 6, min 12), Coca-Cola (pack 24, min 24)
        #
        #   Cafetaria: counts 8 days ago and 1 day ago (7 days apart)
        #     Leffe 60 -> 32: 4 per day.  target 4 x 9 + 24 = 60, stock 32 -> 2 packs = 48
        #     Spa   20 -> 13: 1 per day.  target 1 x 4 + 12 = 16, stock 13 -> 1 pack  = 6
        #     Cola  30 -> 30: 0 per day.  target 24, stock 30            -> Sufficient
        #     Duvel 10 -> 5 : inactive, never in the proposal
        #   Afdelingsbar: one count 2 days ago, so no consumption data
        #     Leffe 5  -> NoHistory, under the minimum 24  -> 1 pack = 24
        #     Spa   30 -> NoHistory, above the minimum 12  -> 0
        #     Cola  never counted                          -> NotCounted
        $base = [DateTime]::UtcNow.Date.AddDays(-8).AddHours(10)
        InModuleScope PSBar -Parameters @{ Base = $base } {
            $iso = { param ($time) $time.ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture) }
            $script:TestIds = @{
                Cafe = [guid]::NewGuid().ToString(); Afd1 = [guid]::NewGuid().ToString()
                Brewery = [guid]::NewGuid().ToString(); Wholesale = [guid]::NewGuid().ToString()
                Leffe = [guid]::NewGuid().ToString(); Duvel = [guid]::NewGuid().ToString()
                Spa = [guid]::NewGuid().ToString(); Cola = [guid]::NewGuid().ToString()
            }
            $ids = $script:TestIds

            foreach ($location in @(@{ Id = $ids.Cafe; Name = 'Cafetaria'; HostName = 'PSBAR-CAFE' }, @{ Id = $ids.Afd1; Name = 'Afdelingsbar'; HostName = 'PSBAR-AFD1' })) {
                $null = Invoke-PSBarQuery -As NonQuery -SqlParameters $location `
                    -Query 'INSERT INTO Location (Id, Name, HostName, Active) VALUES (@Id, @Name, @HostName, 1);'
            }
            foreach ($supplier in @(
                    @{ Id = $ids.Brewery;   Name = 'Brouwerij Test'; Email = 'bestel@brouwerij.test'; LeadTimeDays = 2; ReviewDays = 7 },
                    @{ Id = $ids.Wholesale; Name = 'Drankcentrale';  Email = 'order@drankcentrale.test'; LeadTimeDays = 1; ReviewDays = 3 })) {
                $null = Invoke-PSBarQuery -As NonQuery -SqlParameters $supplier `
                    -Query 'INSERT INTO Supplier (Id, Name, Email, LeadTimeDays, ReviewDays) VALUES (@Id, @Name, @Email, @LeadTimeDays, @ReviewDays);'
            }
            foreach ($product in @(
                    @{ Id = $ids.Leffe; Name = 'Leffe Blond 33cl'; Category = 'Bier';      SupplierId = $ids.Brewery;   PackSize = 24; MinStock = 24; Active = 1 },
                    @{ Id = $ids.Duvel; Name = 'Duvel 33cl';       Category = 'Bier';      SupplierId = $ids.Brewery;   PackSize = 24; MinStock = 12; Active = 0 },
                    @{ Id = $ids.Spa;   Name = 'Spa Blauw 50cl';   Category = 'Water';     SupplierId = $ids.Wholesale; PackSize = 6;  MinStock = 12; Active = 1 },
                    @{ Id = $ids.Cola;  Name = 'Coca-Cola 33cl';   Category = 'Frisdrank'; SupplierId = $ids.Wholesale; PackSize = 24; MinStock = 24; Active = 1 })) {
                $null = Invoke-PSBarQuery -As NonQuery -SqlParameters $product -Query @'
INSERT INTO Product (Id, Name, Category, SupplierId, PackSize, MinStock, Active, UpdatedUtc)
VALUES (@Id, @Name, @Category, @SupplierId, @PackSize, @MinStock, @Active, '2026-11-28T07:00:00Z');
'@
            }

            $addCount = {
                param ($locationId, $time, $lines)
                $countId = [guid]::NewGuid().ToString()
                $null = Invoke-PSBarQuery -As NonQuery -SqlParameters @{ Id = $countId; LocationId = $locationId; CountedUtc = (& $iso $time) } `
                    -Query "INSERT INTO StockCount (Id, LocationId, CountedUtc, CountedBy, SyncedUtc) VALUES (@Id, @LocationId, @CountedUtc, 'BAR\teller1', @CountedUtc);"
                foreach ($productId in $lines.Keys) {
                    $null = Invoke-PSBarQuery -As NonQuery -SqlParameters @{ CountId = $countId; ProductId = $productId; Quantity = $lines[$productId] } `
                        -Query 'INSERT INTO StockCountLine (CountId, ProductId, Quantity) VALUES (@CountId, @ProductId, @Quantity);'
                }
            }
            & $addCount $ids.Cafe $Base @{ ($ids.Leffe) = 60; ($ids.Spa) = 20; ($ids.Cola) = 30; ($ids.Duvel) = 10 }
            & $addCount $ids.Cafe $Base.AddDays(7) @{ ($ids.Leffe) = 32; ($ids.Spa) = 13; ($ids.Cola) = 30; ($ids.Duvel) = 5 }
            & $addCount $ids.Afd1 $Base.AddDays(6) @{ ($ids.Leffe) = 5; ($ids.Spa) = 30 }
        }
    }

    AfterAll {
        # Release SQLite file handles before Pester deletes TestDrive (see Database.Tests.ps1).
        [GC]::Collect()
        [GC]::WaitForPendingFinalizers()
        [GC]::Collect()
    }

    BeforeEach {
        Set-TestConfig -HostRole 'Central' -DataPath $dataPath
    }

    It 'proposes only the lines to order, sorted by supplier, location and product' {
        $lines = @(Get-PSBarOrderProposal -WarningAction SilentlyContinue)

        $lines.Count | Should -Be 3
        $lines[0].PSObject.TypeNames | Should -Contain 'PSBar.OrderLine'
        ($lines | ForEach-Object { "$($_.Supplier)/$($_.Location)/$($_.Product)" }) -join ',' |
            Should -Be 'Brouwerij Test/Afdelingsbar/Leffe Blond 33cl,Brouwerij Test/Cafetaria/Leffe Blond 33cl,Drankcentrale/Cafetaria/Spa Blauw 50cl'
    }

    It 'computes the quantity from the stock, the consumption and the supplier' {
        $lines = @(Get-PSBarOrderProposal -WarningAction SilentlyContinue)

        $leffe = $lines | Where-Object { ($_.Location -eq 'Cafetaria') -and ($_.Product -eq 'Leffe Blond 33cl') }
        $leffe.CurrentStock | Should -Be 32
        $leffe.AvgPerDay | Should -Be 4
        $leffe.TargetStock | Should -Be 60
        $leffe.PackSize | Should -Be 24
        $leffe.Packs | Should -Be 2
        $leffe.OrderQuantity | Should -Be 48
        $leffe.Reason | Should -Be 'Consumption'
        $leffe.SupplierEmail | Should -Be 'bestel@brouwerij.test'

        $spa = $lines | Where-Object { $_.Product -eq 'Spa Blauw 50cl' }
        $spa.AvgPerDay | Should -Be 1
        $spa.TargetStock | Should -Be 16
        $spa.Packs | Should -Be 1
        $spa.OrderQuantity | Should -Be 6
    }

    It 'orders up to the minimum for a product without consumption data (NoHistory)' {
        $lines = @(Get-PSBarOrderProposal -Location 'Afdelingsbar' -WarningAction SilentlyContinue)

        $lines.Count | Should -Be 1
        $lines[0].Product | Should -Be 'Leffe Blond 33cl'
        $lines[0].AvgPerDay | Should -BeNullOrEmpty
        $lines[0].OrderQuantity | Should -Be 24
        $lines[0].Reason | Should -Be 'NoHistory'
    }

    It 'also returns the lines with nothing to order with -IncludeZero' {
        $lines = @(Get-PSBarOrderProposal -IncludeZero -WarningAction SilentlyContinue)

        $lines.Count | Should -Be 5
        ($lines | Where-Object { $_.Product -eq 'Coca-Cola 33cl' }).Reason | Should -Be 'Sufficient'
        ($lines | Where-Object { ($_.Location -eq 'Afdelingsbar') -and ($_.Product -eq 'Spa Blauw 50cl') }).OrderQuantity | Should -Be 0
    }

    It 'never proposes an inactive product' {
        $lines = @(Get-PSBarOrderProposal -IncludeZero -WarningAction SilentlyContinue)

        @($lines | Where-Object { $_.Product -like 'Duvel*' }).Count | Should -Be 0
    }

    It 'skips a product that was never counted, with a NotCounted warning' {
        $lines = @(Get-PSBarOrderProposal -IncludeZero -WarningVariable warnings -WarningAction SilentlyContinue)

        @($lines | Where-Object { ($_.Location -eq 'Afdelingsbar') -and ($_.Product -eq 'Coca-Cola 33cl') }).Count | Should -Be 0
        @($warnings | Where-Object { "$_" -like "NotCounted:*'Afdelingsbar'*Coca-Cola 33cl*" }).Count | Should -Be 1
    }

    It 'filters on the supplier with wildcards' {
        $lines = @(Get-PSBarOrderProposal -Supplier 'Drank*' -IncludeZero -WarningAction SilentlyContinue)

        $lines.Count | Should -Be 3
        @($lines | Where-Object { $_.Supplier -ne 'Drankcentrale' }).Count | Should -Be 0
    }

    It 'filters on several locations with wildcards' {
        $lines = @(Get-PSBarOrderProposal -Location 'Caf*', 'Afd*' -WarningAction SilentlyContinue)

        $lines.Count | Should -Be 3
    }

    It 'warns when no location matches' {
        $lines = @(Get-PSBarOrderProposal -Location 'Kantine' -WarningVariable warnings -WarningAction SilentlyContinue)

        $lines.Count | Should -Be 0
        $warnings | Should -BeLike '*Kantine*'
    }

    It 'refuses without the Manager role' {
        Mock -ModuleName PSBar -CommandName Get-PSBarIdentityGroup -MockWith { 'BAR\PSBar-Tellers' }

        { Get-PSBarOrderProposal } | Should -Throw -ExpectedMessage '*Manager*'
    }

    It 'refuses on an endpoint' {
        Set-TestConfig -HostRole 'Endpoint' -DataPath $dataPath

        { Get-PSBarOrderProposal } | Should -Throw
    }
}
