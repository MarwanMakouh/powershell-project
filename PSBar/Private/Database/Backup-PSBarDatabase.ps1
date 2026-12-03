function Backup-PSBarDatabase {
    <#
    .SYNOPSIS
        Makes a consistent copy of a SQLite database, also while it is in use.

    .DESCRIPTION
        Never copies the file itself: a copy of an open SQLite file can catch
        a write halfway (or miss the data that is still in the journal), and
        then the copy is broken. Instead SQLite makes the copy itself, inside
        a read transaction, so the copy is one consistent moment:

          VACUUM INTO   with SQLite 3.27 or newer (PowerShell 7 with the
                        shipped PSSQLite has 3.30). Writes a new, compact
                        database file.
          Online Backup API (SQLiteConnection.BackupDatabase)
                        with an older SQLite: Windows PowerShell 5.1 loads
                        the shipped System.Data.SQLite 1.0.96, which has
                        SQLite 3.8.8 and no VACUUM INTO. The backup API copies
                        every page of the database in one go, under a lock,
                        so the result is just as consistent.

        The target file must not exist yet. Its folder is made when needed.

        Returns one object with Path, SizeBytes and Method ('VacuumInto' or
        'BackupApi').

    .PARAMETER Destination
        Path of the new backup file.

    .PARAMETER DataSource
        Path of the database. Default: the database of this host
        (Get-PSBarDatabasePath).

    .EXAMPLE
        Backup-PSBarDatabase -Destination 'C:\ProgramData\PSBar\backup\psbar-20261203-033000.db'
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Destination,

        [ValidateNotNullOrEmpty()]
        [string]$DataSource
    )

    Assert-PSBarSqliteAvailable
    if (-not $PSBoundParameters.ContainsKey('DataSource')) { $DataSource = Get-PSBarDatabasePath }
    if (-not (Test-Path -LiteralPath $DataSource -PathType Leaf)) {
        throw "The database $DataSource does not exist, so there is nothing to back up."
    }
    if (Test-Path -LiteralPath $Destination) {
        throw "The backup file $Destination exists already."
    }
    $folder = Split-Path -Path $Destination -Parent
    if (-not (Test-Path -LiteralPath $folder -PathType Container)) {
        $null = New-Item -Path $folder -ItemType Directory -Force -ErrorAction Stop
    }

    $source = Open-PSBarDatabase -DataSource $DataSource
    try {
        $version = [version](Invoke-SqliteQuery -SQLiteConnection $source -Query 'SELECT sqlite_version();' -As SingleValue -ErrorAction Stop)
        if ($version -ge [version]'3.27.0') {
            # The target is a parameter, like every value in a PSBar query.
            $null = Invoke-SqliteQuery -SQLiteConnection $source -Query 'VACUUM INTO @Target;' -SqlParameters @{ Target = $Destination } -ErrorAction Stop
            $method = 'VacuumInto'
        }
        else {
            $target = New-SQLiteConnection -DataSource $Destination -ErrorAction Stop
            try {
                # All pages (-1) in one step, no progress callback, no retry delay.
                $source.BackupDatabase($target, 'main', 'main', -1, $null, 0)
            }
            finally {
                $target.Close()
                $target.Dispose()
            }
            $method = 'BackupApi'
        }
    }
    catch {
        Remove-Item -LiteralPath $Destination -Force -ErrorAction SilentlyContinue
        throw "The backup of $DataSource to $Destination failed: $($_.Exception.Message)"
    }
    finally {
        $source.Close()
        $source.Dispose()
    }

    [PSCustomObject]@{
        Path      = $Destination
        SizeBytes = (Get-Item -LiteralPath $Destination).Length
        Method    = $method
    }
}
