BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

    # A fresh central host per test: configuration in the module's cache, an
    # empty database, one location and two products. Returns their Ids.
    function Initialize-SyncCentral {
        $dataPath   = Join-Path -Path $TestDrive -ChildPath ('central-' + [guid]::NewGuid().ToString('N'))
        $locationId = [guid]::NewGuid().ToString()
        $products   = @([guid]::NewGuid().ToString(), [guid]::NewGuid().ToString())

        InModuleScope PSBar -Parameters @{ DataPath = $dataPath; LogPath = (Join-Path -Path $TestDrive -ChildPath 'logs') } {
            $script:PSBarConfig = @{
                HostRole                  = 'Central'
                LocationName              = ''
                LocationId                = ''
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

        InModuleScope PSBar -Parameters @{ LocationId = $locationId; Products = $products } {
            $null = Invoke-PSBarQuery -As NonQuery `
                -Query 'INSERT INTO Location (Id, Name, HostName, Active) VALUES (@Id, @Name, @HostName, 1);' `
                -SqlParameters @{ Id = $LocationId; Name = 'Cafetaria'; HostName = 'PSBAR-CAFE' }
            $names = @('Leffe Blond 33cl', 'Spa Blauw 50cl')
            for ($i = 0; $i -lt 2; $i++) {
                $null = Invoke-PSBarQuery -As NonQuery `
                    -Query "INSERT INTO Product (Id, Name, Category, UpdatedUtc) VALUES (@Id, @Name, 'Bier', '2026-12-01T07:00:00Z');" `
                    -SqlParameters @{ Id = $Products[$i]; Name = $names[$i] }
            }
        }
        [PSCustomObject]@{ LocationId = $locationId; Products = $products }
    }

    # What Export-PSBarPendingData returns on an endpoint.
    function New-PendingData {
        param ([string]$LocationId, [object[]]$Counts = @(), [object[]]$Deliveries = @())
        [PSCustomObject]@{
            PSTypeName = 'PSBar.PendingData'
            LocationId = $LocationId
            HostName   = 'PSBAR-CAFE'
            UtcNow     = [DateTime]::UtcNow.ToString('o')
            Counts     = $Counts
            Deliveries = $Deliveries
            HasMore    = $false
        }
    }

    function New-TestCount {
        param ([string]$LocationId, [object[]]$Lines)
        [PSCustomObject]@{
            Id = [guid]::NewGuid().ToString(); LocationId = $LocationId
            CountedUtc = '2026-12-02T08:00:00Z'; CountedBy = 'BAR\test.teller'; Lines = $Lines
        }
    }

    function New-TestDelivery {
        param ([string]$LocationId, [string]$ProductId, [int]$Quantity)
        [PSCustomObject]@{
            Id = [guid]::NewGuid().ToString(); LocationId = $LocationId; ProductId = $ProductId
            Quantity = $Quantity; DeliveredUtc = '2026-12-02T09:00:00Z'; RegisteredBy = 'BAR\test.teller'
        }
    }

    # The number of rows in a table of the central database.
    function Get-RowCount {
        param ([ValidateSet('StockCount', 'StockCountLine', 'Delivery')][string]$Table)
        InModuleScope PSBar -Parameters @{ Table = $Table } {
            # The table name is one of three fixed names (ValidateSet), never user input.
            [int](Invoke-PSBarQuery -As Scalar -Query "SELECT COUNT(*) FROM $Table;")
        }
    }
}

Describe 'Merge-PSBarPendingData' -Tag 'Integration' {
    BeforeAll {
        Mock -ModuleName PSBar -CommandName Write-PSBarEventLogEntry -MockWith { }
    }

    AfterAll {
        # Release SQLite file handles before Pester deletes TestDrive (see Database.Tests.ps1).
        [GC]::Collect()
        [GC]::WaitForPendingFinalizers()
        [GC]::Collect()
    }

    BeforeEach {
        $central = Initialize-SyncCentral
    }

    It 'saves new rows and accepts them, with the time of arrival in SyncedUtc' {
        $count = New-TestCount -LocationId $central.LocationId -Lines @(
            [PSCustomObject]@{ ProductId = $central.Products[0]; Quantity = 10 }
            [PSCustomObject]@{ ProductId = $central.Products[1]; Quantity = 30 }
        )
        $delivery = New-TestDelivery -LocationId $central.LocationId -ProductId $central.Products[0] -Quantity 24
        $pending  = New-PendingData -LocationId $central.LocationId -Counts $count -Deliveries $delivery

        $result = InModuleScope PSBar -Parameters @{ Pending = $pending } { Merge-PSBarPendingData -InputObject $Pending }

        $result.PSObject.TypeNames | Should -Contain 'PSBar.MergeResult'
        @($result.AcceptedCountIds) | Should -Be @($count.Id)
        @($result.AcceptedDeliveryIds) | Should -Be @($delivery.Id)
        @($result.Rejected).Count | Should -Be 0
        $result.CountsInserted | Should -Be 1
        $result.DeliveriesInserted | Should -Be 1
        $result.RowsRejected | Should -Be 0

        Get-RowCount -Table StockCount | Should -Be 1
        Get-RowCount -Table StockCountLine | Should -Be 2
        Get-RowCount -Table Delivery | Should -Be 1
        $synced = InModuleScope PSBar -Parameters @{ Id = $count.Id } {
            Invoke-PSBarQuery -As Scalar -Query 'SELECT SyncedUtc FROM StockCount WHERE Id = @Id;' -SqlParameters @{ Id = $Id }
        }
        $synced | Should -Be $result.ArrivedUtc
        # The time of the count itself is kept as it was on the endpoint.
        InModuleScope PSBar -Parameters @{ Id = $count.Id } {
            Invoke-PSBarQuery -As Scalar -Query 'SELECT CountedUtc FROM StockCount WHERE Id = @Id;' -SqlParameters @{ Id = $Id }
        } | Should -Be '2026-12-02T08:00:00Z'
    }

    It 'creates no duplicates when the same data is merged twice, and accepts it again' {
        $count = New-TestCount -LocationId $central.LocationId -Lines @(
            [PSCustomObject]@{ ProductId = $central.Products[0]; Quantity = 10 }
        )
        $delivery = New-TestDelivery -LocationId $central.LocationId -ProductId $central.Products[1] -Quantity 12
        $pending  = New-PendingData -LocationId $central.LocationId -Counts $count -Deliveries $delivery

        $first  = InModuleScope PSBar -Parameters @{ Pending = $pending } { Merge-PSBarPendingData -InputObject $Pending }
        $second = InModuleScope PSBar -Parameters @{ Pending = $pending } { Merge-PSBarPendingData -InputObject $Pending }

        Get-RowCount -Table StockCount | Should -Be 1
        Get-RowCount -Table StockCountLine | Should -Be 1
        Get-RowCount -Table Delivery | Should -Be 1

        $first.CountsInserted | Should -Be 1
        $second.CountsInserted | Should -Be 0
        $second.CountsAlreadyPresent | Should -Be 1
        $second.DeliveriesAlreadyPresent | Should -Be 1
        # Still accepted, so the endpoint can still confirm them.
        @($second.AcceptedCountIds) | Should -Be @($count.Id)
        @($second.AcceptedDeliveryIds) | Should -Be @($delivery.Id)
    }

    It 'refuses a whole count with an unknown product, with a reason, and accepts the other rows' {
        $unknownProduct = [guid]::NewGuid().ToString()
        $badCount = New-TestCount -LocationId $central.LocationId -Lines @(
            [PSCustomObject]@{ ProductId = $central.Products[0]; Quantity = 10 }
            [PSCustomObject]@{ ProductId = $unknownProduct;      Quantity = 5 }
        )
        $goodCount = New-TestCount -LocationId $central.LocationId -Lines @(
            [PSCustomObject]@{ ProductId = $central.Products[1]; Quantity = 30 }
        )
        $delivery = New-TestDelivery -LocationId $central.LocationId -ProductId $central.Products[0] -Quantity 24
        $pending  = New-PendingData -LocationId $central.LocationId -Counts $badCount, $goodCount -Deliveries $delivery

        $result = InModuleScope PSBar -Parameters @{ Pending = $pending } { Merge-PSBarPendingData -InputObject $Pending }

        @($result.AcceptedCountIds) | Should -Be @($goodCount.Id)
        @($result.AcceptedCountIds) | Should -Not -Contain $badCount.Id
        @($result.AcceptedDeliveryIds) | Should -Be @($delivery.Id)
        $result.RowsRejected | Should -Be 1
        $result.Rejected[0].Id | Should -Be $badCount.Id
        $result.Rejected[0].Type | Should -Be 'StockCount'
        $result.Rejected[0].Reason | Should -BeLike "*unknown product*$unknownProduct*"

        # Nothing of the refused count was saved, also not its known product.
        InModuleScope PSBar -Parameters @{ Id = $badCount.Id } {
            [int](Invoke-PSBarQuery -As Scalar -Query 'SELECT COUNT(*) FROM StockCountLine WHERE CountId = @Id;' -SqlParameters @{ Id = $Id })
        } | Should -Be 0
        Get-RowCount -Table StockCount | Should -Be 1
        Get-RowCount -Table Delivery | Should -Be 1
    }

    It 'refuses a delivery for an unknown location or with an invalid quantity' {
        $wrongLocation = New-TestDelivery -LocationId ([guid]::NewGuid().ToString()) -ProductId $central.Products[0] -Quantity 24
        $negative      = New-TestDelivery -LocationId $central.LocationId -ProductId $central.Products[0] -Quantity 1
        $negative.Quantity = -3
        $pending = New-PendingData -LocationId $central.LocationId -Deliveries $wrongLocation, $negative

        $result = InModuleScope PSBar -Parameters @{ Pending = $pending } { Merge-PSBarPendingData -InputObject $Pending }

        @($result.AcceptedDeliveryIds).Count | Should -Be 0
        $result.RowsRejected | Should -Be 2
        ($result.Rejected | Where-Object { $_.Id -eq $wrongLocation.Id }).Reason | Should -BeLike '*unknown location*'
        ($result.Rejected | Where-Object { $_.Id -eq $negative.Id }).Reason | Should -BeLike '*invalid quantity*'
        Get-RowCount -Table Delivery | Should -Be 0
    }

    It 'accepts an empty batch without writing anything' {
        $result = InModuleScope PSBar -Parameters @{ Pending = (New-PendingData -LocationId $central.LocationId) } {
            Merge-PSBarPendingData -InputObject $Pending
        }

        @($result.AcceptedCountIds).Count | Should -Be 0
        @($result.AcceptedDeliveryIds).Count | Should -Be 0
        $result.RowsRejected | Should -Be 0
    }

    It 'rolls everything back when an insert fails halfway' {
        $count = New-TestCount -LocationId $central.LocationId -Lines @(
            [PSCustomObject]@{ ProductId = $central.Products[0]; Quantity = 10 }
        )
        $delivery = New-TestDelivery -LocationId $central.LocationId -ProductId $central.Products[1] -Quantity 12
        $pending  = New-PendingData -LocationId $central.LocationId -Counts $count -Deliveries $delivery

        # The count and its line are written for real first; then the
        # delivery insert fails. Every other query runs as usual: Pester 6
        # does not fall back to the real command when no filter matches, so
        # a default mock passes every other call on to the real function,
        # taken before any mock exists. In a mock body the parameters of the
        # call are in $PesterBoundParameters ($PSBoundParameters is empty).
        $realQuery = InModuleScope PSBar { Get-Command -Name Invoke-PSBarQuery -CommandType Function }
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -MockWith { & $realQuery @PesterBoundParameters }
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter {
            $Query -like 'INSERT OR IGNORE INTO Delivery*'
        } -MockWith {
            throw 'Simulated failure: the disk is full.'
        }

        {
            InModuleScope PSBar -Parameters @{ Pending = $pending } { Merge-PSBarPendingData -InputObject $Pending }
        } | Should -Throw -ExpectedMessage '*nothing was saved*Simulated failure*'

        Should -Invoke -ModuleName PSBar -CommandName Invoke-PSBarQuery -Times 1 -Exactly -ParameterFilter {
            $Query -like 'INSERT OR IGNORE INTO Delivery*'
        }
        # The count that was inserted before the failure is gone again.
        Get-RowCount -Table StockCount | Should -Be 0
        Get-RowCount -Table StockCountLine | Should -Be 0
        Get-RowCount -Table Delivery | Should -Be 0
    }

    It 'refuses to run on an endpoint' {
        InModuleScope PSBar { $script:PSBarConfig.HostRole = 'Endpoint'; $script:PSBarConfig.LocationName = 'Cafetaria' }
        $pending = New-PendingData -LocationId $central.LocationId

        { InModuleScope PSBar -Parameters @{ Pending = $pending } { Merge-PSBarPendingData -InputObject $Pending } } |
            Should -Throw -ExpectedMessage '*central host*'
    }
}
