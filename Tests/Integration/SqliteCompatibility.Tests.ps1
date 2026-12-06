BeforeDiscovery {
    # The SQLite version that this PowerShell loads with the shipped PSSQLite.
    # Read during discovery, so it appears in the name of the Describe block:
    # in the test output and in the NUnit results of every CI run.
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force
    $versionDb = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath ('psbar-version-' + [guid]::NewGuid().ToString('N') + '.db')
    $sqliteVersion = & (Get-Module -Name PSBar) {
        param ($Path)
        Invoke-PSBarQuery -DataSource $Path -Query 'SELECT sqlite_version();' -As Scalar
    } $versionDb
    [GC]::Collect()
    [GC]::WaitForPendingFinalizers()
    Remove-Item -Path $versionDb -Force -ErrorAction SilentlyContinue
}

BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

    # The oldest SQLite that any PSBar host runs: Windows PowerShell 5.1 loads
    # System.Data.SQLite 1.0.96 from PSBar\vendor, with SQLite 3.8.8.3. The bar
    # locations and the scheduled tasks run in 5.1.
    $minimumVersion = [version]'3.8.8'

    # A new database for one test, opened as the module opens it.
    function New-TestDatabase {
        Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N') + '.db')
    }
}

AfterAll {
    # Windows PowerShell 5.1 can keep a closed SQLite file open until the
    # garbage collector runs; then Pester cannot remove TestDrive.
    [GC]::Collect()
    [GC]::WaitForPendingFinalizers()
    [GC]::Collect()
}

Describe "SQL features of PSBar on SQLite $sqliteVersion (PowerShell $($PSVersionTable.PSVersion))" -Tag 'Integration' {
    BeforeAll {
        # Some tests fail a statement on purpose; that is logged as an error.
        Mock -ModuleName PSBar -CommandName Write-PSBarLog -MockWith { }
    }

    It 'loads the SQLite version of the shipped PSSQLite: 3.8.8.3 on Windows PowerShell 5.1, 3.30.1 on PowerShell 7' {
        $version = InModuleScope PSBar -Parameters @{ Db = (New-TestDatabase) } {
            Invoke-PSBarQuery -DataSource $Db -Query 'SELECT sqlite_version();' -As Scalar
        }

        [version]$version | Should -BeGreaterOrEqual $minimumVersion
        if ($PSVersionTable.PSEdition -eq 'Desktop') {
            $version | Should -Be '3.8.8.3' -Because 'docs/design.md describes this version for Windows PowerShell 5.1'
        }
        else {
            $version | Should -Be '3.30.1' -Because 'docs/design.md describes this version for PowerShell 7'
        }
    }

    It 'sets PRAGMA foreign_keys and busy_timeout on every connection (Open-PSBarDatabase)' {
        $settings = InModuleScope PSBar -Parameters @{ Db = (New-TestDatabase) } {
            $connection = Open-PSBarDatabase -DataSource $Db
            try {
                @{
                    ForeignKeys = [int](Invoke-PSBarQuery -SQLiteConnection $connection -Query 'PRAGMA foreign_keys;' -As Scalar)
                    BusyTimeout = [int](Invoke-PSBarQuery -SQLiteConnection $connection -Query 'PRAGMA busy_timeout;' -As Scalar)
                }
            }
            finally {
                $connection.Close(); $connection.Dispose()
            }
        }

        $settings.ForeignKeys | Should -Be 1
        $settings.BusyTimeout | Should -Be 5000
    }

    It 'applies every migration in PSBar\Data\schema (partial indexes, unique indexes with COLLATE NOCASE, ADD COLUMN, table rebuild with RENAME TO)' {
        $db = New-TestDatabase
        $result = Initialize-PSBarDatabase -Path $db
        $migrationCount = @(Get-ChildItem -Path (Join-Path -Path $repoRoot -ChildPath 'PSBar\Data\schema') -Filter '*.sql').Count

        @($result.AppliedMigrations).Count | Should -Be $migrationCount
        $indexes = InModuleScope PSBar -Parameters @{ Db = $db } {
            @(Invoke-PSBarQuery -DataSource $Db -Query "SELECT name FROM sqlite_master WHERE type = 'index' AND sql IS NOT NULL;") | ForEach-Object { $_.name }
        }
        $indexes | Should -Contain 'IX_StockCount_Unsynced'
        $indexes | Should -Contain 'UX_Product_Name'
        $indexes | Should -Contain 'IX_SyncLog_Location_Started'
    }

    It 'uses a partial index for the open rows (CREATE INDEX ... WHERE)' {
        $count = InModuleScope PSBar -Parameters @{ Db = (New-TestDatabase) } {
            Invoke-PSBarTransaction -DataSource $Db -ScriptBlock {
                param ($connection)
                $null = Invoke-PSBarQuery -SQLiteConnection $connection -As NonQuery -Query 'CREATE TABLE T (Id TEXT PRIMARY KEY, SyncedUtc TEXT);'
                $null = Invoke-PSBarQuery -SQLiteConnection $connection -As NonQuery -Query 'CREATE INDEX IX_T_Open ON T (Id) WHERE SyncedUtc IS NULL;'
                $null = Invoke-PSBarQuery -SQLiteConnection $connection -As NonQuery -Query "INSERT INTO T (Id, SyncedUtc) VALUES ('a', NULL), ('b', '2026-12-06T10:00:00Z');"
            }
            Invoke-PSBarQuery -DataSource $Db -Query 'SELECT COUNT(*) FROM T WHERE SyncedUtc IS NULL;' -As Scalar
        }

        [int]$count | Should -Be 1
    }

    It 'skips an existing row with INSERT OR IGNORE, as Merge-PSBarPendingData does' {
        $result = InModuleScope PSBar -Parameters @{ Db = (New-TestDatabase) } {
            $null = Invoke-PSBarQuery -DataSource $Db -As NonQuery -Query 'CREATE TABLE T (Id TEXT PRIMARY KEY, Quantity INTEGER NOT NULL);'
            $first  = Invoke-PSBarQuery -DataSource $Db -As NonQuery -Query 'INSERT OR IGNORE INTO T (Id, Quantity) VALUES (@Id, @Quantity);' -SqlParameters @{ Id = 'a'; Quantity = 1 }
            $second = Invoke-PSBarQuery -DataSource $Db -As NonQuery -Query 'INSERT OR IGNORE INTO T (Id, Quantity) VALUES (@Id, @Quantity);' -SqlParameters @{ Id = 'a'; Quantity = 2 }
            @{
                First    = [int]$first
                Second   = [int]$second
                Quantity = [int](Invoke-PSBarQuery -DataSource $Db -Query "SELECT Quantity FROM T WHERE Id = 'a';" -As Scalar)
            }
        }

        $result.First | Should -Be 1
        $result.Second | Should -Be 0
        $result.Quantity | Should -Be 1
    }

    It 'inserts and then updates a row with Invoke-PSBarUpsert, without ON CONFLICT' {
        $outcomes = InModuleScope PSBar -Parameters @{ Db = (New-TestDatabase) } {
            $null = Initialize-PSBarDatabase -Path $Db
            $values = @{ Id = [guid]::NewGuid().ToString(); Name = 'Brouwerij Test'; Email = 'orders@test.bar.lab'; LeadTimeDays = 2; ReviewDays = 7 }
            Invoke-PSBarTransaction -DataSource $Db -ScriptBlock {
                param ($connection)
                Invoke-PSBarUpsert -SQLiteConnection $connection -Table Supplier -SqlParameters $values
                Invoke-PSBarUpsert -SQLiteConnection $connection -Table Supplier -SqlParameters $values
                $values.ReviewDays = 14
                Invoke-PSBarUpsert -SQLiteConnection $connection -Table Supplier -SqlParameters $values
            }
        }

        (@($outcomes) -join ',') | Should -Be 'Inserted,Unchanged,Updated'
    }

    It 'rolls back the whole transaction after BEGIN IMMEDIATE when a statement fails (CHECK constraint)' {
        $count = InModuleScope PSBar -Parameters @{ Db = (New-TestDatabase) } {
            $null = Invoke-PSBarQuery -DataSource $Db -As NonQuery -Query 'CREATE TABLE T (Id TEXT PRIMARY KEY, Quantity INTEGER NOT NULL CHECK (Quantity >= 0));'
            try {
                Invoke-PSBarTransaction -DataSource $Db -ScriptBlock {
                    param ($connection)
                    $null = Invoke-PSBarQuery -SQLiteConnection $connection -As NonQuery -Query "INSERT INTO T (Id, Quantity) VALUES ('a', 1);"
                    $null = Invoke-PSBarQuery -SQLiteConnection $connection -As NonQuery -Query "INSERT INTO T (Id, Quantity) VALUES ('b', -1);"
                }
            }
            catch {
                Write-Verbose "Expected: $($_.Exception.Message)"
            }
            Invoke-PSBarQuery -DataSource $Db -Query 'SELECT COUNT(*) FROM T;' -As Scalar
        }

        [int]$count | Should -Be 0
    }

    It 'enforces foreign keys and ON DELETE CASCADE' {
        $result = InModuleScope PSBar -Parameters @{ Db = (New-TestDatabase) } {
            $connection = Open-PSBarDatabase -DataSource $Db
            try {
                $null = Invoke-PSBarQuery -SQLiteConnection $connection -As NonQuery -Query 'CREATE TABLE P (Id TEXT PRIMARY KEY);'
                $null = Invoke-PSBarQuery -SQLiteConnection $connection -As NonQuery -Query 'CREATE TABLE C (PId TEXT NOT NULL REFERENCES P (Id) ON DELETE CASCADE);'
                $null = Invoke-PSBarQuery -SQLiteConnection $connection -As NonQuery -Query "INSERT INTO P (Id) VALUES ('p'); INSERT INTO C (PId) VALUES ('p');"
                $refused = $false
                try {
                    $null = Invoke-PSBarQuery -SQLiteConnection $connection -As NonQuery -Query "INSERT INTO C (PId) VALUES ('missing');"
                }
                catch {
                    $refused = $true
                }
                $null = Invoke-PSBarQuery -SQLiteConnection $connection -As NonQuery -Query "DELETE FROM P WHERE Id = 'p';"
                @{ Refused = $refused; Children = [int](Invoke-PSBarQuery -SQLiteConnection $connection -Query 'SELECT COUNT(*) FROM C;' -As Scalar) }
            }
            finally {
                $connection.Close(); $connection.Dispose()
            }
        }

        $result.Refused | Should -BeTrue
        $result.Children | Should -Be 0
    }

    It 'supports LIMIT with a parameter, IN with a subquery with ORDER BY and LIMIT, COALESCE, MAX, SUM, LEFT JOIN and a correlated subquery' {
        $rows = InModuleScope PSBar -Parameters @{ Db = (New-TestDatabase) } {
            $null = Invoke-PSBarQuery -DataSource $Db -As NonQuery -Query @'
CREATE TABLE C (Id TEXT PRIMARY KEY, CountedUtc TEXT NOT NULL);
CREATE TABLE L (CountId TEXT NOT NULL, Quantity INTEGER NOT NULL);
CREATE TABLE D (Id TEXT PRIMARY KEY, Quantity INTEGER NOT NULL, DeliveredUtc TEXT NOT NULL);
INSERT INTO C VALUES ('c1', '2026-12-01T10:00:00Z'), ('c2', '2026-12-02T10:00:00Z'), ('c3', '2026-12-03T10:00:00Z');
INSERT INTO L VALUES ('c1', 5), ('c2', 7), ('c3', 9);
INSERT INTO D VALUES ('d1', 24, '2026-12-01T12:00:00Z');
'@
            @(Invoke-PSBarQuery -DataSource $Db -SqlParameters @{ Limit = 2 } -Query @'
SELECT c.Id,
       l.Quantity,
       (SELECT COALESCE(SUM(d.Quantity), 0) FROM D d WHERE d.DeliveredUtc > c.CountedUtc) AS DeliveredSince,
       (SELECT MAX(c2.CountedUtc) FROM C c2) AS LastCount
  FROM C c
  LEFT JOIN L l ON l.CountId = c.Id
 WHERE c.Id IN (SELECT Id FROM C ORDER BY CountedUtc, Id LIMIT @Limit)
 ORDER BY c.CountedUtc;
'@)
        }

        $rows.Count | Should -Be 2
        $rows[0].Id | Should -Be 'c1'
        [int]$rows[0].DeliveredSince | Should -Be 24
        [int]$rows[1].DeliveredSince | Should -Be 0
        $rows[0].LastCount | Should -Be '2026-12-03T10:00:00Z'
    }

    It 'returns changes() and PRAGMA integrity_check' {
        $result = InModuleScope PSBar -Parameters @{ Db = (New-TestDatabase) } {
            $null = Invoke-PSBarQuery -DataSource $Db -As NonQuery -Query "CREATE TABLE T (Id TEXT PRIMARY KEY, A INTEGER); INSERT INTO T VALUES ('a', 1), ('b', 1);"
            @{
                Changed   = [int](Invoke-PSBarQuery -DataSource $Db -As NonQuery -Query 'UPDATE T SET A = 2;')
                Integrity = [string](Invoke-PSBarQuery -DataSource $Db -Query 'PRAGMA integrity_check;' -As Scalar)
            }
        }

        $result.Changed | Should -Be 2
        $result.Integrity | Should -Be 'ok'
    }

    It 'makes a backup with the Online Backup API (Backup-PSBarDatabase)' {
        $result = InModuleScope PSBar -Parameters @{ Db = (New-TestDatabase); Target = (New-TestDatabase) } {
            $null = Initialize-PSBarDatabase -Path $Db
            $null = Invoke-PSBarQuery -DataSource $Db -As NonQuery -Query "INSERT INTO Supplier (Id, Name) VALUES ('s1', 'Brouwerij Test');"
            $backup = Backup-PSBarDatabase -DataSource $Db -Destination $Target
            @{
                Method    = $backup.Method
                Integrity = [string](Invoke-PSBarQuery -DataSource $Target -Query 'PRAGMA integrity_check;' -As Scalar)
                Suppliers = [int](Invoke-PSBarQuery -DataSource $Target -Query 'SELECT COUNT(*) FROM Supplier;' -As Scalar)
            }
        }

        $result.Method | Should -Be 'BackupApi'
        $result.Integrity | Should -Be 'ok'
        $result.Suppliers | Should -Be 1
    }
}

Describe 'SQL syntax in the module' {
    BeforeAll {
        # SQL that needs a newer SQLite than 3.8.8.3, with the version that
        # added it. Case-sensitive: PSBar writes SQL keywords in capitals, so
        # an English sentence such as "Returning ..." does not match.
        $newerSyntax = [ordered]@{
            'ON CONFLICT ... DO (upsert, SQLite 3.24)'          = 'ON CONFLICT\s*(\([^)]*\))?\s*DO\b'
            'window functions with OVER (SQLite 3.25)'          = '\bOVER\s*\('
            'ALTER TABLE ... RENAME COLUMN (SQLite 3.25)'       = 'RENAME\s+COLUMN'
            'VACUUM INTO (SQLite 3.27)'                         = 'VACUUM\s+INTO'
            'NULLS FIRST / NULLS LAST (SQLite 3.30)'            = 'NULLS\s+(FIRST|LAST)'
            'FILTER (WHERE ...) (SQLite 3.30)'                  = '\bFILTER\s*\(\s*WHERE'
            'generated columns (SQLite 3.31)'                   = 'GENERATED\s+ALWAYS'
            'IIF() (SQLite 3.32)'                               = '\bIIF\s*\('
            'RETURNING (SQLite 3.35)'                           = '\bRETURNING\b'
            'ALTER TABLE ... DROP COLUMN (SQLite 3.35)'         = 'DROP\s+COLUMN'
            'MATERIALIZED common table expressions (3.35)'      = '\bMATERIALIZED\b'
            'STRICT tables (SQLite 3.37)'                       = '\)\s*STRICT\b'
            'JSON functions (built in since SQLite 3.38)'       = '\bjson_\w+\s*\('
        }

        # Every string in the module code (comments and help are no strings),
        # and the migrations without their -- comments.
        $moduleRoot = Join-Path -Path $repoRoot -ChildPath 'PSBar'
        $sqlTexts = New-Object -TypeName 'System.Collections.Generic.List[object]'
        $codeFiles = @(Get-ChildItem -Path (Join-Path -Path $moduleRoot -ChildPath 'Public'), (Join-Path -Path $moduleRoot -ChildPath 'Private') -Filter '*.ps1' -File -Recurse) +
                     @(Get-Item -Path (Join-Path -Path $moduleRoot -ChildPath 'PSBar.psm1'))
        foreach ($file in $codeFiles) {
            $tokens      = $null
            $parseErrors = $null
            $null = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$tokens, [ref]$parseErrors)
            foreach ($token in $tokens) {
                if ($token -is [System.Management.Automation.Language.StringToken]) {
                    $sqlTexts.Add([PSCustomObject]@{ File = $file.Name; Line = $token.Extent.StartLineNumber; Text = $token.Value })
                }
            }
        }
        foreach ($file in @(Get-ChildItem -Path (Join-Path -Path $moduleRoot -ChildPath 'Data\schema') -Filter '*.sql' -File)) {
            $lineNumber = 0
            foreach ($line in (Get-Content -Path $file.FullName)) {
                $lineNumber++
                $sqlTexts.Add([PSCustomObject]@{ File = $file.Name; Line = $lineNumber; Text = ($line -replace '--.*$', '') })
            }
        }
    }

    It 'finds the SQL of the module' {
        # A sanity check of the scan itself: these statements are known to exist.
        @($sqlTexts | Where-Object { $_.Text -cmatch 'INSERT OR IGNORE' }).Count | Should -BeGreaterThan 0
        @($sqlTexts | Where-Object { $_.Text -cmatch 'CREATE INDEX' }).Count | Should -BeGreaterThan 0
    }

    It 'uses no SQL that needs a newer SQLite than 3.8.8.3, the version of Windows PowerShell 5.1' {
        $found = foreach ($feature in $newerSyntax.Keys) {
            foreach ($text in $sqlTexts) {
                if ($text.Text -cmatch $newerSyntax[$feature]) { '{0} in {1}, line {2}' -f $feature, $text.File, $text.Line }
            }
        }

        @($found) | Should -BeNullOrEmpty -Because 'the bar locations run Windows PowerShell 5.1 with SQLite 3.8.8.3'
    }
}
