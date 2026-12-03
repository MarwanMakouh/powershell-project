BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

    # A fresh endpoint per test: configuration in the module's cache, an empty
    # database in its own folder, the location and three products.
    # Returns the Ids, so a test can add counts and deliveries.
    function Initialize-SyncEndpoint {
        $dataPath   = Join-Path -Path $TestDrive -ChildPath ('endpoint-' + [guid]::NewGuid().ToString('N'))
        $locationId = [guid]::NewGuid().ToString()

        InModuleScope PSBar -Parameters @{ DataPath = $dataPath; LogPath = (Join-Path -Path $TestDrive -ChildPath 'logs'); LocationId = $locationId } {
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
                SyncBatchSize             = 500
                StaleSyncHours            = 26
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
        $null = Initialize-PSBarDatabase -Path (Join-Path -Path $dataPath -ChildPath 'psbar.db')

        $products = @([guid]::NewGuid().ToString(), [guid]::NewGuid().ToString(), [guid]::NewGuid().ToString())
        InModuleScope PSBar -Parameters @{ LocationId = $locationId; Products = $products } {
            $null = Invoke-PSBarQuery -As NonQuery `
                -Query 'INSERT INTO Location (Id, Name, HostName, Active) VALUES (@Id, @Name, @HostName, 1);' `
                -SqlParameters @{ Id = $LocationId; Name = 'Cafetaria'; HostName = 'PSBAR-CAFE' }
            $names = @('Leffe Blond 33cl', 'Spa Blauw 50cl', 'Coca-Cola 33cl')
            for ($i = 0; $i -lt 3; $i++) {
                $null = Invoke-PSBarQuery -As NonQuery `
                    -Query "INSERT INTO Product (Id, Name, Category, UpdatedUtc) VALUES (@Id, @Name, 'Bier', '2026-12-01T07:00:00Z');" `
                    -SqlParameters @{ Id = $Products[$i]; Name = $names[$i] }
            }
        }
        [PSCustomObject]@{ LocationId = $locationId; Products = $products }
    }

    # A stock count with one line per product in -Quantities; returns its Id.
    function Add-TestCount {
        param ([string]$LocationId, [string]$CountedUtc, [string[]]$ProductIds, [int[]]$Quantities)
        $countId = [guid]::NewGuid().ToString()
        InModuleScope PSBar -Parameters @{ CountId = $countId; LocationId = $LocationId; CountedUtc = $CountedUtc; ProductIds = $ProductIds; Quantities = $Quantities } {
            $null = Invoke-PSBarQuery -As NonQuery `
                -Query "INSERT INTO StockCount (Id, LocationId, CountedUtc, CountedBy) VALUES (@Id, @LocationId, @CountedUtc, 'BAR\test.teller');" `
                -SqlParameters @{ Id = $CountId; LocationId = $LocationId; CountedUtc = $CountedUtc }
            for ($i = 0; $i -lt $ProductIds.Count; $i++) {
                $null = Invoke-PSBarQuery -As NonQuery `
                    -Query 'INSERT INTO StockCountLine (CountId, ProductId, Quantity) VALUES (@CountId, @ProductId, @Quantity);' `
                    -SqlParameters @{ CountId = $CountId; ProductId = $ProductIds[$i]; Quantity = $Quantities[$i] }
            }
        }
        $countId
    }

    # A delivery; returns its Id.
    function Add-TestDelivery {
        param ([string]$LocationId, [string]$DeliveredUtc, [string]$ProductId, [int]$Quantity)
        $deliveryId = [guid]::NewGuid().ToString()
        InModuleScope PSBar -Parameters @{ Id = $deliveryId; LocationId = $LocationId; DeliveredUtc = $DeliveredUtc; ProductId = $ProductId; Quantity = $Quantity } {
            $null = Invoke-PSBarQuery -As NonQuery `
                -Query "INSERT INTO Delivery (Id, LocationId, ProductId, Quantity, DeliveredUtc, RegisteredBy) VALUES (@Id, @LocationId, @ProductId, @Quantity, @DeliveredUtc, 'BAR\test.teller');" `
                -SqlParameters @{ Id = $Id; LocationId = $LocationId; ProductId = $ProductId; Quantity = $Quantity; DeliveredUtc = $DeliveredUtc }
        }
        $deliveryId
    }

    function Get-SyncedUtc {
        param ([ValidateSet('StockCount', 'Delivery')][string]$Table, [string]$Id)
        InModuleScope PSBar -Parameters @{ Table = $Table; Id = $Id } {
            # The table name is one of two fixed names (ValidateSet), never user input.
            Invoke-PSBarQuery -As Scalar -Query "SELECT SyncedUtc FROM $Table WHERE Id = @Id;" -SqlParameters @{ Id = $Id }
        }
    }
}

Describe 'Export-PSBarPendingData and Complete-PSBarSync' -Tag 'Integration' {
    BeforeAll {
        # The test user is a Manager; the real event log is never used.
        Mock -ModuleName PSBar -CommandName Get-PSBarIdentityGroup -MockWith { 'BAR\PSBar-Managers' }
        Mock -ModuleName PSBar -CommandName Write-PSBarEventLogEntry -MockWith { }
    }

    AfterAll {
        # Release SQLite file handles before Pester deletes TestDrive (see Database.Tests.ps1).
        [GC]::Collect()
        [GC]::WaitForPendingFinalizers()
        [GC]::Collect()
    }

    BeforeEach {
        $endpoint = Initialize-SyncEndpoint
    }

    It 'exports a stock count with its three lines' {
        $countId = Add-TestCount -LocationId $endpoint.LocationId -CountedUtc '2026-12-02T08:00:00Z' `
                                 -ProductIds $endpoint.Products -Quantities 10, 30, 12

        $pending = Export-PSBarPendingData

        $pending.PSObject.TypeNames | Should -Contain 'PSBar.PendingData'
        $pending.LocationId | Should -Be $endpoint.LocationId
        $pending.HostName | Should -Be $env:COMPUTERNAME
        { [DateTime]::Parse($pending.UtcNow, [Globalization.CultureInfo]::InvariantCulture) } | Should -Not -Throw
        $pending.HasMore | Should -BeFalse
        @($pending.Deliveries).Count | Should -Be 0
        @($pending.Counts).Count | Should -Be 1

        $count = $pending.Counts[0]
        $count.Id | Should -Be $countId
        $count.LocationId | Should -Be $endpoint.LocationId
        $count.CountedUtc | Should -Be '2026-12-02T08:00:00Z'
        @($count.Lines).Count | Should -Be 3
        ($count.Lines | Where-Object { $_.ProductId -eq $endpoint.Products[1] }).Quantity | Should -Be 30
        (@($count.Lines | ForEach-Object { $_.Quantity }) | Measure-Object -Sum).Sum | Should -Be 52
    }

    It 'changes nothing while exporting' {
        $countId    = Add-TestCount -LocationId $endpoint.LocationId -CountedUtc '2026-12-02T08:00:00Z' -ProductIds $endpoint.Products[0] -Quantities 5
        $deliveryId = Add-TestDelivery -LocationId $endpoint.LocationId -DeliveredUtc '2026-12-02T09:00:00Z' -ProductId $endpoint.Products[0] -Quantity 24

        $null = Export-PSBarPendingData
        $again = Export-PSBarPendingData

        Get-SyncedUtc -Table StockCount -Id $countId | Should -BeNullOrEmpty
        Get-SyncedUtc -Table Delivery -Id $deliveryId | Should -BeNullOrEmpty
        @($again.Counts).Count | Should -Be 1
        @($again.Deliveries).Count | Should -Be 1
    }

    It 'no longer exports a count after Complete-PSBarSync' {
        $countId    = Add-TestCount -LocationId $endpoint.LocationId -CountedUtc '2026-12-02T08:00:00Z' -ProductIds $endpoint.Products -Quantities 1, 2, 3
        $deliveryId = Add-TestDelivery -LocationId $endpoint.LocationId -DeliveredUtc '2026-12-02T09:00:00Z' -ProductId $endpoint.Products[2] -Quantity 12

        $completion = Complete-PSBarSync -CountId $countId -DeliveryId $deliveryId
        $pending    = Export-PSBarPendingData

        $completion.PSObject.TypeNames | Should -Contain 'PSBar.SyncCompletion'
        $completion.CountsUpdated | Should -Be 1
        $completion.DeliveriesUpdated | Should -Be 1
        Get-SyncedUtc -Table StockCount -Id $countId | Should -Be $completion.SyncedUtc
        Get-SyncedUtc -Table Delivery -Id $deliveryId | Should -Match '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$'
        @($pending.Counts).Count | Should -Be 0
        @($pending.Deliveries).Count | Should -Be 0
        $pending.HasMore | Should -BeFalse
    }

    It 'returns 2 of 5 open rows with BatchSize 2, the oldest first, and HasMore' {
        # Five open rows, added out of time order: counts and deliveries mixed.
        $null    = Add-TestDelivery -LocationId $endpoint.LocationId -DeliveredUtc '2026-12-02T12:00:00Z' -ProductId $endpoint.Products[0] -Quantity 1
        $oldest  = Add-TestCount    -LocationId $endpoint.LocationId -CountedUtc   '2026-12-02T08:00:00Z' -ProductIds $endpoint.Products[0] -Quantities 4
        $null    = Add-TestCount    -LocationId $endpoint.LocationId -CountedUtc   '2026-12-02T11:00:00Z' -ProductIds $endpoint.Products[1] -Quantities 6
        $second  = Add-TestDelivery -LocationId $endpoint.LocationId -DeliveredUtc '2026-12-02T09:00:00Z' -ProductId $endpoint.Products[1] -Quantity 24
        $null    = Add-TestDelivery -LocationId $endpoint.LocationId -DeliveredUtc '2026-12-02T10:00:00Z' -ProductId $endpoint.Products[2] -Quantity 12

        $pending = Export-PSBarPendingData -BatchSize 2

        (@($pending.Counts).Count + @($pending.Deliveries).Count) | Should -Be 2
        $pending.HasMore | Should -BeTrue
        $pending.Counts[0].Id | Should -Be $oldest
        $pending.Deliveries[0].Id | Should -Be $second
    }

    It 'gives HasMore false when the batch holds every open row' {
        $null = Add-TestCount    -LocationId $endpoint.LocationId -CountedUtc   '2026-12-02T08:00:00Z' -ProductIds $endpoint.Products[0] -Quantities 4
        $null = Add-TestDelivery -LocationId $endpoint.LocationId -DeliveredUtc '2026-12-02T09:00:00Z' -ProductId $endpoint.Products[1] -Quantity 24

        $pending = Export-PSBarPendingData -BatchSize 2

        (@($pending.Counts).Count + @($pending.Deliveries).Count) | Should -Be 2
        $pending.HasMore | Should -BeFalse
    }

    It 'uses SyncBatchSize from the configuration by default' {
        InModuleScope PSBar { $script:PSBarConfig.SyncBatchSize = 1 }
        $null = Add-TestDelivery -LocationId $endpoint.LocationId -DeliveredUtc '2026-12-02T09:00:00Z' -ProductId $endpoint.Products[0] -Quantity 1
        $null = Add-TestDelivery -LocationId $endpoint.LocationId -DeliveredUtc '2026-12-02T10:00:00Z' -ProductId $endpoint.Products[0] -Quantity 2

        $pending = Export-PSBarPendingData

        @($pending.Deliveries).Count | Should -Be 1
        $pending.HasMore | Should -BeTrue
    }

    It 'gives no error when Complete-PSBarSync gets the same Ids twice' {
        $countId    = Add-TestCount -LocationId $endpoint.LocationId -CountedUtc '2026-12-02T08:00:00Z' -ProductIds $endpoint.Products[0] -Quantities 5
        $deliveryId = Add-TestDelivery -LocationId $endpoint.LocationId -DeliveredUtc '2026-12-02T09:00:00Z' -ProductId $endpoint.Products[0] -Quantity 24

        $first  = Complete-PSBarSync -CountId $countId -DeliveryId $deliveryId -ErrorAction Stop
        $syncedAfterFirst = Get-SyncedUtc -Table StockCount -Id $countId
        $second = Complete-PSBarSync -CountId $countId -DeliveryId $deliveryId -ErrorAction Stop

        $first.CountsUpdated | Should -Be 1
        $first.DeliveriesUpdated | Should -Be 1
        $second.CountsUpdated | Should -Be 0
        $second.DeliveriesUpdated | Should -Be 0
        # The first confirmation time is kept.
        Get-SyncedUtc -Table StockCount -Id $countId | Should -Be $syncedAfterFirst
    }

    It 'skips an unknown Id without an error and marks only the given rows' {
        $marked = Add-TestDelivery -LocationId $endpoint.LocationId -DeliveredUtc '2026-12-02T09:00:00Z' -ProductId $endpoint.Products[0] -Quantity 24
        $open   = Add-TestDelivery -LocationId $endpoint.LocationId -DeliveredUtc '2026-12-02T10:00:00Z' -ProductId $endpoint.Products[1] -Quantity 12

        $completion = Complete-PSBarSync -DeliveryId $marked, ([guid]::NewGuid()) -CountId ([guid]::NewGuid()) -ErrorAction Stop

        $completion.DeliveriesUpdated | Should -Be 1
        $completion.CountsUpdated | Should -Be 0
        Get-SyncedUtc -Table Delivery -Id $open | Should -BeNullOrEmpty
    }

    It 'marks nothing under -WhatIf' {
        $deliveryId = Add-TestDelivery -LocationId $endpoint.LocationId -DeliveredUtc '2026-12-02T09:00:00Z' -ProductId $endpoint.Products[0] -Quantity 24

        Complete-PSBarSync -DeliveryId $deliveryId -WhatIf

        Get-SyncedUtc -Table Delivery -Id $deliveryId | Should -BeNullOrEmpty
    }

    It 'refuses to run on the central host' {
        InModuleScope PSBar { $script:PSBarConfig.HostRole = 'Central' }

        { Export-PSBarPendingData } | Should -Throw -ExpectedMessage '*endpoint*'
        { Complete-PSBarSync -CountId ([guid]::NewGuid()) } | Should -Throw -ExpectedMessage '*endpoint*'
    }
}
