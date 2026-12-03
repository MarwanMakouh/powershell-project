# Lab tests: run against the real lab, on PSBAR-CENTRAL, as an account with the
# Admin role (for example BAR\Administrator, member of PSBar-Admins), after
# Deployment.Lab.Tests.ps1 (PSBar must be installed on the endpoints).
#
#   Invoke-Pester -Path C:\PSBar\Tests\Lab -TagFilter Lab -Output Detailed
#
# They change the lab: a stock count is saved on PSBAR-CAFE and synchronized
# to the central database, where it stays (it is real data, like a count by a
# teller).
#
# Tagged 'Lab': Invoke-PSBarTests.ps1 (and so the CI) skips them by default.
# All code is inside BeforeAll and It, never at the top of the file: Pester
# runs the top of every file during discovery, also when the tag is skipped,
# and in the CI there is no lab and no configuration.

Describe 'Synchronization in the lab' -Tag 'Lab' {
    BeforeAll {
        $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
        Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

        $config = Get-PSBarConfig -Force
        if ($config.HostRole -ne 'Central') {
            throw "The lab tests run on the central host; this computer has HostRole '$($config.HostRole)'."
        }
        $cafe = 'PSBAR-CAFE'
        if (@($config.Endpoints | ForEach-Object { $_.HostName }) -notcontains $cafe) {
            throw "$cafe is not in Endpoints in the configuration."
        }

        # Runs a query on the central database (the database functions are private).
        function Invoke-CentralQuery {
            param ([string]$Query, [hashtable]$SqlParameters = @{}, [string]$As = 'Rows')
            InModuleScope PSBar -Parameters @{ Query = $Query; SqlParameters = $SqlParameters; As = $As } {
                Invoke-PSBarQuery -Query $Query -SqlParameters $SqlParameters -As $As -ErrorAction Stop
            }
        }

        # The number of rows on PSBAR-CAFE that still wait for the sync.
        function Get-CafeOpenRowCount {
            Invoke-Command -ComputerName $cafe -ErrorAction Stop -ScriptBlock {
                $module = Import-Module -Name PSBar -Force -PassThru -ErrorAction Stop
                & $module {
                    [int](Invoke-PSBarQuery -As Scalar -ErrorAction Stop -Query @'
SELECT (SELECT COUNT(*) FROM StockCount WHERE SyncedUtc IS NULL)
     + (SELECT COUNT(*) FROM Delivery WHERE SyncedUtc IS NULL);
'@)
                }
            }
        }

        $location = @(Invoke-CentralQuery -Query 'SELECT Id, Name FROM Location WHERE HostName = @HostName COLLATE NOCASE;' `
                                          -SqlParameters @{ HostName = $cafe }) | Select-Object -First 1
        if ($null -eq $location) {
            throw "The central database has no Location for $cafe. Run Deployment.Lab.Tests.ps1 (Install-PSBar) first."
        }
        $syncStartedUtc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture)

        # A stock count on PSBAR-CAFE: one line for the first product, with a
        # quantity that is easy to recognize.
        $quantity = 7
        $saved = Invoke-Command -ComputerName $cafe -ErrorAction Stop -ArgumentList $quantity -ScriptBlock {
            param ($quantity)
            Import-Module -Name PSBar -Force -ErrorAction Stop
            $product = Get-PSBarProduct -ErrorAction Stop | Select-Object -First 1
            if ($null -eq $product) { throw 'PSBAR-CAFE has no products: run Install-PSBar -Force.' }
            $count = New-PSBarStockCount -ProductId $product.Id -Quantity $quantity -Confirm:$false -ErrorAction Stop
            New-Object -TypeName PSObject -Property @{ CountId = [string]$count.Id; ProductId = [string]$product.Id; ProductName = [string]$product.Name }
        }

        $firstSync = Sync-PSBarData -ComputerName $cafe -Confirm:$false
    }

    It 'synchronizes PSBAR-CAFE with status Synced' {
        $firstSync.Status | Should -Be 'Synced' -Because $firstSync.Message
        $firstSync.CountsPulled | Should -BeGreaterOrEqual 1
        $firstSync.RowsRejected | Should -Be 0
    }

    It 'has the stock count of PSBAR-CAFE in the central database, with its line' {
        $count = @(Invoke-CentralQuery -Query 'SELECT Id, LocationId, SyncedUtc FROM StockCount WHERE Id = @Id;' -SqlParameters @{ Id = $saved.CountId })
        $lines = @(Invoke-CentralQuery -Query 'SELECT ProductId, Quantity FROM StockCountLine WHERE CountId = @Id;' -SqlParameters @{ Id = $saved.CountId })

        $count.Count | Should -Be 1
        [string]$count[0].LocationId | Should -Be ([string]$location.Id)
        [string]$count[0].SyncedUtc | Should -Not -BeNullOrEmpty
        $lines.Count | Should -Be 1
        [string]$lines[0].ProductId | Should -Be $saved.ProductId
        [int]$lines[0].Quantity | Should -Be $quantity
    }

    It 'leaves no open rows on PSBAR-CAFE' {
        Get-CafeOpenRowCount | Should -Be 0
    }

    It 'gives no duplicates when it synchronizes twice' {
        $secondSync = Sync-PSBarData -ComputerName $cafe -SkipCatalog -Confirm:$false

        $secondSync.Status | Should -Be 'NothingToSync' -Because $secondSync.Message
        $secondSync.CountsPulled | Should -Be 0
        [int](Invoke-CentralQuery -As Scalar -Query 'SELECT COUNT(*) FROM StockCount WHERE Id = @Id;' -SqlParameters @{ Id = $saved.CountId }) | Should -Be 1
        [int](Invoke-CentralQuery -As Scalar -Query 'SELECT COUNT(*) FROM StockCountLine WHERE CountId = @Id;' -SqlParameters @{ Id = $saved.CountId }) | Should -Be 1
        Get-CafeOpenRowCount | Should -Be 0
    }

    It 'shows the count in Get-PSBarStock -Location on the central host' {
        $stock = @(Get-PSBarStock -Location ([WildcardPattern]::Escape([string]$location.Name)) -WarningAction SilentlyContinue |
                   Where-Object { $_.ProductId -eq $saved.ProductId })

        $stock.Count | Should -Be 1
        $stock[0].LastCountQuantity | Should -Be $quantity
    }

    It 'shows LastSyncUtc of PSBAR-CAFE in Test-PSBarEndpoint, without sync issues' {
        $status = Test-PSBarEndpoint -ComputerName $cafe

        $status.LastSyncUtc | Should -Not -BeNullOrEmpty
        # Same ISO 8601 layout in UTC, so a text comparison is a time comparison.
        $status.LastSyncUtc | Should -BeGreaterOrEqual $syncStartedUtc
        @($status.Issues | Where-Object { $_ -like 'Sync:*' }).Count | Should -Be 0 -Because (@($status.Issues) -join ' ')
    }

    It 'has a SyncLog row for each sync of this run' {
        $runs = @(Get-PSBarSyncLog -Location ([WildcardPattern]::Escape([string]$location.Name)) -Since ([DateTime]::Parse($syncStartedUtc).ToUniversalTime()))

        $runs.Count | Should -BeGreaterOrEqual 2
        @($runs | Where-Object { $_.Status -eq 'Running' }).Count | Should -Be 0
    }
}
