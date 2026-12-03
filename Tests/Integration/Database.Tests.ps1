BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

    # The real migrations. Tests compare against these, so a new migration
    # does not require changing every test.
    $schemaPath     = Join-Path -Path $repoRoot -ChildPath 'PSBar\Data\schema'
    $migrationFiles = @(Get-ChildItem -Path $schemaPath -Filter '*.sql' -File | Sort-Object -Property Name)
    $latestVersion  = [int](($migrationFiles[-1].Name -split '_')[0])
}

Describe 'PSBar database' -Tag 'Integration' {
    BeforeAll {
        # The data folder does not exist yet: Initialize-PSBarDatabase must create it.
        $dbPath = Join-Path -Path $TestDrive -ChildPath 'data\psbar.db'
        $firstRun = Initialize-PSBarDatabase -Path $dbPath
    }

    AfterAll {
        # Under Windows PowerShell 5.1 (.NET Framework) System.Data.SQLite can
        # keep the database file open after the connection is closed, until the
        # garbage collector finalizes it. Pester then cannot delete TestDrive.
        # Force that cleanup now, so the result does not depend on timing.
        [GC]::Collect()
        [GC]::WaitForPendingFinalizers()
        [GC]::Collect()
    }

    It 'creates the database with all tables at the latest schema version' {
        $firstRun.Created | Should -BeTrue
        $firstRun.SchemaVersion | Should -Be $latestVersion
        (@($firstRun.AppliedMigrations) -join ',') | Should -Be (($migrationFiles | ForEach-Object { $_.Name }) -join ',')
        Test-Path -Path $dbPath -PathType Leaf | Should -BeTrue

        $tables = InModuleScope PSBar -Parameters @{ Db = $dbPath } {
            Invoke-PSBarQuery -DataSource $Db -Query "SELECT name FROM sqlite_master WHERE type = 'table';" |
                ForEach-Object { $_.name }
        }
        foreach ($table in 'SchemaVersion', 'Location', 'Supplier', 'Product', 'StockCount',
                           'StockCountLine', 'Delivery', 'SyncLog') {
            $tables | Should -Contain $table
        }
    }

    It 'applies nothing on a second run' {
        $secondRun = Initialize-PSBarDatabase -Path $dbPath
        $secondRun.Created | Should -BeFalse
        @($secondRun.AppliedMigrations).Count | Should -Be 0
        $secondRun.SchemaVersion | Should -Be $latestVersion
    }

    It 'rejects a row with an invalid foreign key' {
        InModuleScope PSBar -Parameters @{ Db = $dbPath } {
            $parameters = @{
                Id         = [guid]::NewGuid().ToString()
                LocationId = [guid]::NewGuid().ToString()   # no such location
                CountedUtc = '2026-11-27T10:00:00Z'
                CountedBy  = 'BAR\test.teller'
            }
            {
                Invoke-PSBarQuery -DataSource $Db -As NonQuery -SqlParameters $parameters `
                    -Query 'INSERT INTO StockCount (Id, LocationId, CountedUtc, CountedBy) VALUES (@Id, @LocationId, @CountedUtc, @CountedBy);'
            } | Should -Throw -ExpectedMessage '*FOREIGN KEY*'
        }
    }

    It 'stores SQL inside a value literally (no SQL injection)' {
        InModuleScope PSBar -Parameters @{ Db = $dbPath } {
            $evilName  = "x'); DROP TABLE Product;--"
            $productId = [guid]::NewGuid().ToString()

            $null = Invoke-PSBarQuery -DataSource $Db -As NonQuery `
                -Query 'INSERT INTO Product (Id, Name, Category, UpdatedUtc) VALUES (@Id, @Name, @Category, @UpdatedUtc);' `
                -SqlParameters @{ Id = $productId; Name = $evilName; Category = 'Test'; UpdatedUtc = '2026-11-27T10:00:00Z' }

            $storedName = Invoke-PSBarQuery -DataSource $Db -As Scalar `
                -Query 'SELECT Name FROM Product WHERE Id = @Id;' -SqlParameters @{ Id = $productId }
            $storedName | Should -BeExactly $evilName

            $productTables = Invoke-PSBarQuery -DataSource $Db -As Scalar `
                -Query "SELECT COUNT(*) FROM sqlite_master WHERE type = 'table' AND name = 'Product';"
            $productTables | Should -Be 1
        }
    }

    It 'rolls back a failing migration and keeps the schema version' {
        # All real migrations plus one broken migration with the next number.
        $schemaFolder = Join-Path -Path $TestDrive -ChildPath 'schema-broken'
        $null = New-Item -Path $schemaFolder -ItemType Directory
        $migrationFiles | Copy-Item -Destination $schemaFolder
        $brokenName = '{0:D3}_broken.sql' -f ($latestVersion + 1)
        Set-Content -Path (Join-Path -Path $schemaFolder -ChildPath $brokenName) -Value @(
            'CREATE TABLE BrokenTable (Id TEXT NOT NULL PRIMARY KEY);'
            'INSERT INTO TableThatDoesNotExist (Id) VALUES (1);'
        )

        InModuleScope PSBar -Parameters @{ Db = $dbPath; SchemaFolder = $schemaFolder; BrokenName = $brokenName; LatestVersion = $latestVersion } {
            { Update-PSBarSchema -DataSource $Db -SchemaPath $SchemaFolder -WarningAction SilentlyContinue } |
                Should -Throw -ExpectedMessage "*$BrokenName failed and was rolled back*"

            Invoke-PSBarQuery -DataSource $Db -As Scalar -Query 'SELECT MAX(Version) FROM SchemaVersion;' |
                Should -Be $LatestVersion
            Invoke-PSBarQuery -DataSource $Db -As Scalar -Query "SELECT COUNT(*) FROM sqlite_master WHERE name = 'BrokenTable';" |
                Should -Be 0
        }
    }
}

Describe 'Migration 002_unique_constraints' -Tag 'Integration' {
    AfterAll {
        # See the AfterAll above: release the SQLite file handles.
        [GC]::Collect()
        [GC]::WaitForPendingFinalizers()
        [GC]::Collect()
    }

    It 'upgrades a version 1 database to version 2 and then refuses a duplicate product' {
        # A schema folder with only migration 001, to build a version 1 database.
        $v1Folder = Join-Path -Path $TestDrive -ChildPath 'schema-v1'
        $null = New-Item -Path $v1Folder -ItemType Directory
        Copy-Item -Path (Join-Path -Path $schemaPath -ChildPath '001_initial.sql') -Destination $v1Folder
        $v1Db = Join-Path -Path $TestDrive -ChildPath 'upgrade.db'

        InModuleScope PSBar -Parameters @{ Db = $v1Db; V1Folder = $v1Folder; SchemaPath = $schemaPath } {
            $insertProduct = 'INSERT INTO Product (Id, Name, Category, UpdatedUtc) VALUES (@Id, @Name, @Category, @UpdatedUtc);'

            # 1. Version 1 database with one product.
            $null = Update-PSBarSchema -DataSource $Db -SchemaPath $V1Folder
            Invoke-PSBarQuery -DataSource $Db -As Scalar -Query 'SELECT MAX(Version) FROM SchemaVersion;' | Should -Be 1
            $null = Invoke-PSBarQuery -DataSource $Db -As NonQuery -Query $insertProduct -SqlParameters @{
                Id = [guid]::NewGuid().ToString(); Name = 'Leffe Blond'; Category = 'Bier'; UpdatedUtc = '2026-11-28T10:00:00Z'
            }

            # 2. Upgrade with the real migrations: only 002 is applied.
            $applied = @(Update-PSBarSchema -DataSource $Db -SchemaPath $SchemaPath | Where-Object { $_.Version -eq 2 })
            $applied.Count | Should -Be 1
            $applied[0].Name | Should -Be '002_unique_constraints.sql'
            Invoke-PSBarQuery -DataSource $Db -As Scalar -Query 'SELECT COUNT(*) FROM SchemaVersion WHERE Version = 2;' | Should -Be 1

            # 3. The existing product survived the upgrade.
            Invoke-PSBarQuery -DataSource $Db -As Scalar -Query 'SELECT COUNT(*) FROM Product;' | Should -Be 1

            # 4. A second product with the same name is refused, also with other capitals.
            {
                Invoke-PSBarQuery -DataSource $Db -As NonQuery -Query $insertProduct -SqlParameters @{
                    Id = [guid]::NewGuid().ToString(); Name = 'leffe blond'; Category = 'Bier'; UpdatedUtc = '2026-11-28T10:05:00Z'
                }
            } | Should -Throw -ExpectedMessage '*UNIQUE*'
            Invoke-PSBarQuery -DataSource $Db -As Scalar -Query 'SELECT COUNT(*) FROM Product;' | Should -Be 1
        }
    }
}

Describe 'Migration 003_sync_details' -Tag 'Integration' {
    AfterAll {
        # See the AfterAll above: release the SQLite file handles.
        [GC]::Collect()
        [GC]::WaitForPendingFinalizers()
        [GC]::Collect()
    }

    It 'upgrades a version 2 database to version 3 with the new SyncLog columns and index' {
        # A schema folder with only migrations 001 and 002, to build a version 2 database.
        $v2Folder = Join-Path -Path $TestDrive -ChildPath 'schema-v2'
        $null = New-Item -Path $v2Folder -ItemType Directory
        foreach ($file in '001_initial.sql', '002_unique_constraints.sql') {
            Copy-Item -Path (Join-Path -Path $schemaPath -ChildPath $file) -Destination $v2Folder
        }
        $v2Db = Join-Path -Path $TestDrive -ChildPath 'upgrade-v2.db'

        InModuleScope PSBar -Parameters @{ Db = $v2Db; V2Folder = $v2Folder; SchemaPath = $schemaPath } {
            # 1. Version 2 database with one location and one sync run.
            $null = Update-PSBarSchema -DataSource $Db -SchemaPath $V2Folder
            Invoke-PSBarQuery -DataSource $Db -As Scalar -Query 'SELECT MAX(Version) FROM SchemaVersion;' | Should -Be 2
            $locationId = [guid]::NewGuid().ToString()
            $syncId     = [guid]::NewGuid().ToString()
            $null = Invoke-PSBarQuery -DataSource $Db -As NonQuery `
                -Query 'INSERT INTO Location (Id, Name, HostName, Active) VALUES (@Id, @Name, @HostName, 1);' `
                -SqlParameters @{ Id = $locationId; Name = 'Cafetaria'; HostName = 'PSBAR-CAFE' }
            $null = Invoke-PSBarQuery -DataSource $Db -As NonQuery `
                -Query "INSERT INTO SyncLog (Id, LocationId, StartedUtc, EndedUtc, RowsPulled, Status) VALUES (@Id, @LocationId, @StartedUtc, @EndedUtc, 7, 'Succeeded');" `
                -SqlParameters @{ Id = $syncId; LocationId = $locationId; StartedUtc = '2026-12-01T02:00:00Z'; EndedUtc = '2026-12-01T02:00:05Z' }

            # 2. Upgrade with the real migrations: 003 is applied.
            $applied = @(Update-PSBarSchema -DataSource $Db -SchemaPath $SchemaPath | Where-Object { $_.Version -eq 3 })
            $applied.Count | Should -Be 1
            $applied[0].Name | Should -Be '003_sync_details.sql'
            Invoke-PSBarQuery -DataSource $Db -As Scalar -Query 'SELECT COUNT(*) FROM SchemaVersion WHERE Version = 3;' | Should -Be 1

            # 3. The new columns exist, with their type.
            $columns = @{}
            Invoke-PSBarQuery -DataSource $Db -Query 'PRAGMA table_info(SyncLog);' | ForEach-Object { $columns[[string]$_.name] = [string]$_.type }
            foreach ($column in 'CountsPulled', 'DeliveriesPulled', 'RowsRejected') {
                $columns.ContainsKey($column) | Should -BeTrue -Because "SyncLog must have the column $column"
                $columns[$column] | Should -Be 'INTEGER'
            }
            $columns['Message'] | Should -Be 'TEXT'

            # 4. The index on (LocationId, StartedUtc) exists.
            $indexColumns = @(Invoke-PSBarQuery -DataSource $Db -Query "PRAGMA index_info('IX_SyncLog_Location_Started');" |
                              Sort-Object -Property seqno | ForEach-Object { [string]$_.name })
            ($indexColumns -join ',') | Should -Be 'LocationId,StartedUtc'

            # 5. The existing sync run survived, with 0 in the new counters and no Message.
            $row = Invoke-PSBarQuery -DataSource $Db -Query 'SELECT RowsPulled, CountsPulled, DeliveriesPulled, RowsRejected, Message FROM SyncLog WHERE Id = @Id;' `
                                     -SqlParameters @{ Id = $syncId }
            [int]$row.RowsPulled | Should -Be 7
            [int]$row.CountsPulled | Should -Be 0
            [int]$row.DeliveriesPulled | Should -Be 0
            [int]$row.RowsRejected | Should -Be 0
            (($null -eq $row.Message) -or ($row.Message -is [DBNull])) | Should -BeTrue

            # 6. A negative counter is refused.
            {
                Invoke-PSBarQuery -DataSource $Db -As NonQuery -Query 'UPDATE SyncLog SET RowsRejected = -1 WHERE Id = @Id;' -SqlParameters @{ Id = $syncId }
            } | Should -Throw -ExpectedMessage '*CHECK*'
        }
    }
}

Describe 'Migration 004_synclog_status' -Tag 'Integration' {
    AfterAll {
        # See the AfterAll above: release the SQLite file handles.
        [GC]::Collect()
        [GC]::WaitForPendingFinalizers()
        [GC]::Collect()
    }

    It 'rebuilds SyncLog with the new statuses and keeps the existing rows' {
        # A schema folder with migrations 001 to 003, to build a version 3 database.
        $v3Folder = Join-Path -Path $TestDrive -ChildPath 'schema-v3'
        $null = New-Item -Path $v3Folder -ItemType Directory
        foreach ($file in '001_initial.sql', '002_unique_constraints.sql', '003_sync_details.sql') {
            Copy-Item -Path (Join-Path -Path $schemaPath -ChildPath $file) -Destination $v3Folder
        }
        $v3Db = Join-Path -Path $TestDrive -ChildPath 'upgrade-v3.db'

        InModuleScope PSBar -Parameters @{ Db = $v3Db; V3Folder = $v3Folder; SchemaPath = $schemaPath } {
            # 1. Version 3 database with a succeeded and a failed run.
            $null = Update-PSBarSchema -DataSource $Db -SchemaPath $V3Folder
            $locationId = [guid]::NewGuid().ToString()
            $succeeded  = [guid]::NewGuid().ToString()
            $failed     = [guid]::NewGuid().ToString()
            $null = Invoke-PSBarQuery -DataSource $Db -As NonQuery `
                -Query 'INSERT INTO Location (Id, Name, HostName, Active) VALUES (@Id, @Name, @HostName, 1);' `
                -SqlParameters @{ Id = $locationId; Name = 'Cafetaria'; HostName = 'PSBAR-CAFE' }
            $insertRun = 'INSERT INTO SyncLog (Id, LocationId, StartedUtc, RowsPulled, Status, ClockSkewSec, CountsPulled, DeliveriesPulled, RowsRejected, Message) ' +
                         'VALUES (@Id, @LocationId, @StartedUtc, @RowsPulled, @Status, 3, @CountsPulled, @DeliveriesPulled, 0, @Message);'
            $null = Invoke-PSBarQuery -DataSource $Db -As NonQuery -Query $insertRun -SqlParameters @{
                Id = $succeeded; LocationId = $locationId; StartedUtc = '2026-12-01T02:00:00Z'; RowsPulled = 5
                Status = 'Succeeded'; CountsPulled = 2; DeliveriesPulled = 3; Message = 'ok'
            }
            $null = Invoke-PSBarQuery -DataSource $Db -As NonQuery -Query $insertRun -SqlParameters @{
                Id = $failed; LocationId = $locationId; StartedUtc = '2026-12-02T02:00:00Z'; RowsPulled = 0
                Status = 'Failed'; CountsPulled = 0; DeliveriesPulled = 0; Message = 'Disk full.'
            }
            # 'Synced' is not allowed yet in version 3.
            {
                Invoke-PSBarQuery -DataSource $Db -As NonQuery -Query "UPDATE SyncLog SET Status = 'Synced' WHERE Id = @Id;" -SqlParameters @{ Id = $failed }
            } | Should -Throw -ExpectedMessage '*CHECK*'

            # 2. Upgrade with the real migrations: 004 is applied.
            $applied = @(Update-PSBarSchema -DataSource $Db -SchemaPath $SchemaPath | Where-Object { $_.Version -eq 4 })
            $applied.Count | Should -Be 1
            $applied[0].Name | Should -Be '004_synclog_status.sql'

            # 3. The rows are kept, with 'Succeeded' renamed to 'Synced'.
            $rows = @(Invoke-PSBarQuery -DataSource $Db -Query 'SELECT Id, Status, RowsPulled, CountsPulled, DeliveriesPulled, ClockSkewSec, Message FROM SyncLog ORDER BY StartedUtc;')
            $rows.Count | Should -Be 2
            $rows[0].Id | Should -Be $succeeded
            $rows[0].Status | Should -Be 'Synced'
            [int]$rows[0].RowsPulled | Should -Be 5
            [int]$rows[0].CountsPulled | Should -Be 2
            [int]$rows[0].DeliveriesPulled | Should -Be 3
            [int]$rows[0].ClockSkewSec | Should -Be 3
            $rows[0].Message | Should -Be 'ok'
            $rows[1].Status | Should -Be 'Failed'
            $rows[1].Message | Should -Be 'Disk full.'

            # 4. The new statuses are allowed, an unknown one is not.
            foreach ($status in 'Running', 'Synced', 'NothingToSync', 'PartiallySynced', 'PendingConfirmation', 'Unreachable', 'Failed') {
                $null = Invoke-PSBarQuery -DataSource $Db -As NonQuery -Query 'UPDATE SyncLog SET Status = @Status WHERE Id = @Id;' `
                                          -SqlParameters @{ Id = $failed; Status = $status }
            }
            {
                Invoke-PSBarQuery -DataSource $Db -As NonQuery -Query "UPDATE SyncLog SET Status = 'Succeeded' WHERE Id = @Id;" -SqlParameters @{ Id = $failed }
            } | Should -Throw -ExpectedMessage '*CHECK*'

            # 5. The index is back, and the foreign key to Location still works.
            $indexColumns = @(Invoke-PSBarQuery -DataSource $Db -Query "PRAGMA index_info('IX_SyncLog_Location_Started');" |
                              Sort-Object -Property seqno | ForEach-Object { [string]$_.name })
            ($indexColumns -join ',') | Should -Be 'LocationId,StartedUtc'
            {
                Invoke-PSBarQuery -DataSource $Db -As NonQuery `
                    -Query "INSERT INTO SyncLog (Id, LocationId, StartedUtc, Status) VALUES (@Id, @LocationId, '2026-12-03T02:00:00Z', 'Running');" `
                    -SqlParameters @{ Id = [guid]::NewGuid().ToString(); LocationId = [guid]::NewGuid().ToString() }
            } | Should -Throw -ExpectedMessage '*FOREIGN KEY*'
            Invoke-PSBarQuery -DataSource $Db -As Scalar -Query "SELECT COUNT(*) FROM sqlite_master WHERE name = 'SyncLog_new';" | Should -Be 0
        }
    }
}
