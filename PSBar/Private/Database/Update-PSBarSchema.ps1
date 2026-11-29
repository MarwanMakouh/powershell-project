function Update-PSBarSchema {
    <#
    .SYNOPSIS
        Brings the database schema up to date by applying the migrations.

    .DESCRIPTION
        Migration files are named NNN_name.sql (for example 001_initial.sql)
        and live in PSBar\Data\schema. The table SchemaVersion records which
        versions are applied.

        Steps:
          1. create SchemaVersion when it does not exist
          2. read the current version (0 for a new database)
          3. find the migration files, sorted numerically
          4. apply every version higher than the current one, each in its own
             transaction together with its row in SchemaVersion

        Stops at the first migration that fails. That migration is rolled
        back completely, so the version stays at the last migration that
        succeeded. Returns one object per applied migration.

    .PARAMETER SchemaPath
        Folder with the migration files. Default: PSBar\Data\schema. Tests
        can pass their own folder.

    .PARAMETER DataSource
        Path of the database. Default: psbar.db in DataPath from the
        configuration.

    .EXAMPLE
        Update-PSBarSchema -DataSource 'C:\ProgramData\PSBar\data\psbar.db'

        Applies the missing migrations and returns one object per migration.

    .EXAMPLE
        Update-PSBarSchema -WhatIf

        Shows which migrations would be applied.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([pscustomobject])]
    param (
        [ValidateNotNullOrEmpty()]
        [string]$SchemaPath = (Join-Path -Path $script:PSBarModuleRoot -ChildPath 'Data\schema'),

        [ValidateNotNullOrEmpty()]
        [string]$DataSource
    )

    Assert-PSBarSqliteAvailable

    if (-not $PSBoundParameters.ContainsKey('DataSource')) {
        $DataSource = Get-PSBarDatabasePath
    }
    if (-not (Test-Path -Path $SchemaPath -PathType Container)) {
        throw "Schema folder not found: '$SchemaPath'."
    }

    # --- 1. SchemaVersion -------------------------------------------------------------
    $versionTableQuery = "SELECT COUNT(*) FROM sqlite_master WHERE type = 'table' AND name = 'SchemaVersion';"
    $hasVersionTable = [int](Invoke-PSBarQuery -DataSource $DataSource -Query $versionTableQuery -As Scalar) -gt 0
    if (-not $hasVersionTable) {
        if ($PSCmdlet.ShouldProcess($DataSource, 'Create table SchemaVersion')) {
            $createQuery = 'CREATE TABLE IF NOT EXISTS SchemaVersion (Version INTEGER PRIMARY KEY, AppliedUtc TEXT NOT NULL);'
            $null = Invoke-PSBarQuery -DataSource $DataSource -Query $createQuery -As NonQuery
            $hasVersionTable = $true
        }
    }

    # --- 2. Current version -------------------------------------------------------------
    $currentVersion = 0
    if ($hasVersionTable) {
        $currentVersion = [int](Invoke-PSBarQuery -DataSource $DataSource -Query 'SELECT COALESCE(MAX(Version), 0) FROM SchemaVersion;' -As Scalar)
    }
    Write-Verbose "Current schema version: $currentVersion"

    # --- 3. Migration files ---------------------------------------------------------------
    $migrations = foreach ($file in (Get-ChildItem -Path $SchemaPath -Filter '*.sql' -File -ErrorAction Stop)) {
        if ($file.Name -match '^(\d+)_.+\.sql$') {
            [PSCustomObject]@{
                Version = [int]$Matches[1]
                Name    = $file.Name
                Path    = $file.FullName
            }
        }
        else {
            Write-Warning "Skipping '$($file.Name)': the name does not match NNN_name.sql."
        }
    }
    # Numeric sort: 10 comes after 9, not between 1 and 2.
    $migrations = @($migrations | Sort-Object -Property Version)

    $duplicates = @($migrations | Group-Object -Property Version | Where-Object { $_.Count -gt 1 })
    if ($duplicates.Count -gt 0) {
        throw "More than one migration file for version(s): $(($duplicates | ForEach-Object { $_.Name }) -join ', ')."
    }

    # --- 4. Apply ---------------------------------------------------------------------------
    foreach ($migration in ($migrations | Where-Object { $_.Version -gt $currentVersion })) {
        if (-not $PSCmdlet.ShouldProcess($DataSource, "Apply migration $($migration.Name)")) {
            continue
        }

        $migrationSql = Get-Content -Path $migration.Path -Raw -Encoding UTF8 -ErrorAction Stop
        $appliedUtc   = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture)

        try {
            # The migration and its version row are one transaction: both are
            # saved, or neither.
            Invoke-PSBarTransaction -DataSource $DataSource -ScriptBlock {
                param ($connection)
                $null = Invoke-PSBarQuery -SQLiteConnection $connection -Query $migrationSql -As NonQuery
                $null = Invoke-PSBarQuery -SQLiteConnection $connection -As NonQuery `
                    -Query 'INSERT INTO SchemaVersion (Version, AppliedUtc) VALUES (@Version, @AppliedUtc);' `
                    -SqlParameters @{ Version = $migration.Version; AppliedUtc = $appliedUtc }
            }
        }
        catch {
            throw "Migration $($migration.Name) failed and was rolled back; the schema stays at version $currentVersion. $($_.Exception.Message)"
        }

        Write-PSBarLog -Message "Applied migration $($migration.Name) to '$DataSource'." -Level Info
        $currentVersion = $migration.Version

        [PSCustomObject]@{
            Version    = $migration.Version
            Name       = $migration.Name
            AppliedUtc = $appliedUtc
        }
    }
}
