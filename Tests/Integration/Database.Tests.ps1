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
