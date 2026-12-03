BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

    # Prepares an endpoint for a test block: configuration in the module's
    # cache, a fresh database, the location and three products.
    function Initialize-TestEndpoint {
        param ([string]$DataPath, [string]$LogPath, [string]$LocationId)

        InModuleScope PSBar -Parameters @{ DataPath = $DataPath; LogPath = $LogPath; LocationId = $LocationId } {
            $script:PSBarConfig = @{
                HostRole                  = 'Endpoint'
                LocationName              = 'Cafetaria'
                LocationId                = $LocationId
                DataPath                  = $DataPath
                LogPath                   = $LogPath
                LogLevel                  = 'Error'
                EventLogSource            = 'PSBar'
                ThrottleLimit             = 5
                ClockSkewThresholdSeconds = 120
                Categories                = @('Bier', 'Wijn', 'Frisdrank', 'Water', 'Chips', 'Chocolade')
                Endpoints                 = @()
                Roles                     = @{
                    Teller  = @('BAR\PSBar-Tellers')
                    Manager = @('BAR\PSBar-Managers')
                    Admin   = @('BAR\PSBar-Admins')
                }
                Mail                      = @{ SmtpServer = 'smtp.bar.lab'; Port = 25; From = 'psbar@bar.lab' }
            }
        }

        $null = Initialize-PSBarDatabase -Path (Join-Path -Path $DataPath -ChildPath 'psbar.db')

        # On a real endpoint this data arrives with Import-PSBarCatalog.
        InModuleScope PSBar -Parameters @{ LocationId = $LocationId } {
            $null = Invoke-PSBarQuery -As NonQuery `
                -Query 'INSERT INTO Location (Id, Name, HostName, Active) VALUES (@Id, @Name, @HostName, 1);' `
                -SqlParameters @{ Id = $LocationId; Name = 'Cafetaria'; HostName = 'PSBAR-CAFE' }
            $insertProduct = 'INSERT INTO Product (Id, Name, Category, PackSize, MinStock, Active, UpdatedUtc) VALUES (@Id, @Name, @Category, 24, @MinStock, 1, @UpdatedUtc);'
            foreach ($product in @(
                    @{ Name = 'Leffe Blond 33cl'; Category = 'Bier';      MinStock = 48 },
                    @{ Name = 'Spa Blauw 50cl';   Category = 'Water';     MinStock = 24 },
                    @{ Name = 'Coca-Cola 33cl';   Category = 'Frisdrank'; MinStock = 12 })) {
                $null = Invoke-PSBarQuery -As NonQuery -Query $insertProduct -SqlParameters @{
                    Id = [guid]::NewGuid().ToString(); Name = $product.Name; Category = $product.Category
                    MinStock = $product.MinStock; UpdatedUtc = '2026-11-28T07:00:00Z'
                }
            }
        }
    }
}

Describe 'Add-PSBarDelivery' -Tag 'Integration' {
    BeforeAll {
        Mock -ModuleName PSBar -CommandName Get-PSBarIdentityGroup -MockWith { 'BAR\PSBar-Tellers' }
        Mock -ModuleName PSBar -CommandName Write-PSBarEventLogEntry -MockWith { }
        Initialize-TestEndpoint -DataPath (Join-Path -Path $TestDrive -ChildPath 'delivery') `
            -LogPath (Join-Path -Path $TestDrive -ChildPath 'logs') -LocationId ([guid]::NewGuid().ToString())
    }

    AfterAll {
        # Release SQLite file handles before Pester deletes TestDrive (see Database.Tests.ps1).
        [GC]::Collect()
        [GC]::WaitForPendingFinalizers()
        [GC]::Collect()
    }

    It 'registers a delivery and returns it' {
        $delivery = Add-PSBarDelivery -ProductName 'leffe blond 33cl' -Quantity 24
        $delivery.Product | Should -Be 'Leffe Blond 33cl'
        $delivery.Quantity | Should -Be 24
        $delivery.DeliveredUtc | Should -Match '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$'

        InModuleScope PSBar -Parameters @{ Id = $delivery.Id } {
            $row = Invoke-PSBarQuery -Query 'SELECT Quantity, SyncedUtc FROM Delivery WHERE Id = @Id;' -SqlParameters @{ Id = $Id }
            $row.Quantity | Should -Be 24
            $row.SyncedUtc | Should -BeNullOrEmpty
        }
    }

    It 'registers one delivery per pipeline object, as from Import-Csv' {
        $csvRows = @(
            [PSCustomObject]@{ ProductName = 'Spa Blauw 50cl'; Quantity = '48' },
            [PSCustomObject]@{ ProductName = 'Coca-Cola 33cl'; Quantity = '24' }
        )
        $deliveries = @($csvRows | Add-PSBarDelivery)
        $deliveries.Count | Should -Be 2
        ($deliveries | Where-Object { $_.Product -eq 'Spa Blauw 50cl' }).Quantity | Should -Be 48
    }

    It 'refuses an unknown product' {
        { Add-PSBarDelivery -ProductName 'Bestaat Niet' -Quantity 5 -ErrorAction Stop } |
            Should -Throw -ExpectedMessage "*'Bestaat Niet'*"
    }

    It 'refuses a quantity of 0' {
        { Add-PSBarDelivery -ProductName 'Spa Blauw 50cl' -Quantity 0 } | Should -Throw
    }
}

Describe 'Get-PSBarStock' -Tag 'Integration' {
    BeforeAll {
        Mock -ModuleName PSBar -CommandName Get-PSBarIdentityGroup -MockWith { 'BAR\PSBar-Tellers' }
        Mock -ModuleName PSBar -CommandName Write-PSBarEventLogEntry -MockWith { }
        Initialize-TestEndpoint -DataPath (Join-Path -Path $TestDrive -ChildPath 'stock') `
            -LogPath (Join-Path -Path $TestDrive -ChildPath 'logs') -LocationId ([guid]::NewGuid().ToString())

        # Worked example, in time order:
        #   07:00  delivery of 100 Leffe   -> BEFORE the count, already in it
        #   08:00  count: 10 Leffe, 30 Spa (Coca-Cola is not counted)
        #   09:00  delivery of 24 Leffe    -> after the count
        # Expected stock: Leffe 10 + 24 = 34, Spa 30 + 0 = 30, Coca-Cola unknown.
        $null = Add-PSBarDelivery -ProductName 'Leffe Blond 33cl' -Quantity 100 -DeliveredUtc '2026-11-28 07:00:00'

        # A fixed moment, so the example does not depend on when the test runs.
        $null = @(
            [PSCustomObject]@{ ProductName = 'Leffe Blond 33cl'; Quantity = 10 },
            [PSCustomObject]@{ ProductName = 'Spa Blauw 50cl';   Quantity = 30 }
        ) | New-PSBarStockCount -CountedUtc '2026-11-28 08:00:00'

        $null = Add-PSBarDelivery -ProductName 'Leffe Blond 33cl' -Quantity 24 -DeliveredUtc '2026-11-28 09:00:00'

        $stockWarnings = $null
        $stock = @(Get-PSBarStock -WarningVariable stockWarnings -WarningAction SilentlyContinue)
    }

    AfterAll {
        [GC]::Collect()
        [GC]::WaitForPendingFinalizers()
        [GC]::Collect()
    }

    It 'calculates last count plus later deliveries: 10 + 24 = 34' {
        $leffe = $stock | Where-Object { $_.Product -eq 'Leffe Blond 33cl' }
        $leffe.LastCountUtc      | Should -Be '2026-11-28T08:00:00Z'
        $leffe.LastCountQuantity | Should -Be 10
        $leffe.DeliveredSince    | Should -Be 24
        $leffe.CurrentStock      | Should -Be 34
        $leffe.MinStock          | Should -Be 48
        $leffe.BelowMinimum      | Should -BeTrue
    }

    It 'does not add deliveries from before the count' {
        $leffe = $stock | Where-Object { $_.Product -eq 'Leffe Blond 33cl' }
        $leffe.CurrentStock | Should -Not -Be 134
    }

    It 'gives a counted product without later deliveries its counted quantity' {
        $spa = $stock | Where-Object { $_.Product -eq 'Spa Blauw 50cl' }
        $spa.CurrentStock   | Should -Be 30
        $spa.DeliveredSince | Should -Be 0
        $spa.BelowMinimum   | Should -BeFalse
    }

    It 'gives a product without a count an empty stock, not 0, and a warning' {
        $cola = $stock | Where-Object { $_.Product -eq 'Coca-Cola 33cl' }
        $cola | Should -Not -BeNullOrEmpty
        $cola.CurrentStock | Should -BeNullOrEmpty
        ($null -eq $cola.CurrentStock) | Should -BeTrue
        ($null -eq $cola.BelowMinimum) | Should -BeTrue
        @($stockWarnings).Count | Should -Be 1
        "$($stockWarnings[0])" | Should -BeLike '*Coca-Cola 33cl*'
    }

    It 'shows only products below the minimum with -BelowMinimum' {
        $below = @(Get-PSBarStock -BelowMinimum -WarningAction SilentlyContinue)
        $below.Count | Should -Be 1
        $below[0].Product | Should -Be 'Leffe Blond 33cl'
    }
}

Describe 'New-PSBarStockCount -CountedUtc' -Tag 'Integration' {
    BeforeAll {
        Mock -ModuleName PSBar -CommandName Get-PSBarIdentityGroup -MockWith { 'BAR\PSBar-Tellers' }
        Mock -ModuleName PSBar -CommandName Write-PSBarEventLogEntry -MockWith { }
        Initialize-TestEndpoint -DataPath (Join-Path -Path $TestDrive -ChildPath 'countedutc') `
            -LogPath (Join-Path -Path $TestDrive -ChildPath 'logs') -LocationId ([guid]::NewGuid().ToString())
        $line = [PSCustomObject]@{ ProductName = 'Leffe Blond 33cl'; Quantity = 12 }
    }

    AfterAll {
        [GC]::Collect()
        [GC]::WaitForPendingFinalizers()
        [GC]::Collect()
    }

    It 'uses the current time without -CountedUtc' {
        $before = [DateTime]::UtcNow.AddSeconds(-1).ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture)
        $count = $line | New-PSBarStockCount
        $after = [DateTime]::UtcNow.AddSeconds(1).ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture)

        $count.CountedUtc | Should -BeGreaterOrEqual $before
        $count.CountedUtc | Should -BeLessOrEqual $after
    }

    It 'saves a time in the past, and takes a time without a time zone as UTC' {
        $count = $line | New-PSBarStockCount -CountedUtc '2026-11-20 21:00:00'

        $count.CountedUtc | Should -Be '2026-11-20T21:00:00Z'
        InModuleScope PSBar -Parameters @{ Id = $count.Id } {
            Invoke-PSBarQuery -As Scalar -Query 'SELECT CountedUtc FROM StockCount WHERE Id = @Id;' -SqlParameters @{ Id = $Id } |
                Should -Be '2026-11-20T21:00:00Z'
        }
    }

    It 'converts a local time to UTC' {
        $utc   = [DateTime]::new(2026, 11, 21, 9, 30, 0, [DateTimeKind]::Utc)
        $count = $line | New-PSBarStockCount -CountedUtc $utc.ToLocalTime()

        $count.CountedUtc | Should -Be '2026-11-21T09:30:00Z'
    }

    It 'refuses a time in the future and saves nothing' {
        $countsBefore = InModuleScope PSBar { [int](Invoke-PSBarQuery -As Scalar -Query 'SELECT COUNT(*) FROM StockCount;') }

        { $line | New-PSBarStockCount -CountedUtc ([DateTime]::UtcNow.AddHours(1)) } | Should -Throw -ExpectedMessage '*in the future*'

        InModuleScope PSBar { [int](Invoke-PSBarQuery -As Scalar -Query 'SELECT COUNT(*) FROM StockCount;') } | Should -Be $countsBefore
    }
}
