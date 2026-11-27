BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force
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

    It 'creates the database with all tables at schema version 1' {
        $firstRun.Created | Should -BeTrue
        $firstRun.SchemaVersion | Should -Be 1
        (@($firstRun.AppliedMigrations) -join ',') | Should -Be '001_initial.sql'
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
        $secondRun.SchemaVersion | Should -Be 1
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
        $schemaFolder = Join-Path -Path $TestDrive -ChildPath 'schema-broken'
        $null = New-Item -Path $schemaFolder -ItemType Directory
        Copy-Item -Path (Join-Path -Path $repoRoot -ChildPath 'PSBar\Data\schema\001_initial.sql') -Destination $schemaFolder
        Set-Content -Path (Join-Path -Path $schemaFolder -ChildPath '002_broken.sql') -Value @(
            'CREATE TABLE BrokenTable (Id TEXT NOT NULL PRIMARY KEY);'
            'INSERT INTO TableThatDoesNotExist (Id) VALUES (1);'
        )

        InModuleScope PSBar -Parameters @{ Db = $dbPath; SchemaFolder = $schemaFolder } {
            { Update-PSBarSchema -DataSource $Db -SchemaPath $SchemaFolder -WarningAction SilentlyContinue } |
                Should -Throw -ExpectedMessage '*002_broken.sql failed and was rolled back*'

            Invoke-PSBarQuery -DataSource $Db -As Scalar -Query 'SELECT MAX(Version) FROM SchemaVersion;' |
                Should -Be 1
            Invoke-PSBarQuery -DataSource $Db -As Scalar -Query "SELECT COUNT(*) FROM sqlite_master WHERE name = 'BrokenTable';" |
                Should -Be 0
        }
    }
}
