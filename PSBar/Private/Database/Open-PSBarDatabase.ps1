function Open-PSBarDatabase {
    <#
    .SYNOPSIS
        Opens a SQLite connection with the PSBar settings applied.

    .DESCRIPTION
        Opens a new connection with New-SQLiteConnection and sets, for this
        connection:

          PRAGMA foreign_keys = ON    SQLite does not check foreign keys
                                      unless this is set, per connection.
          PRAGMA busy_timeout = 5000  wait up to 5 seconds when the database
                                      is locked, instead of failing at once.

        The database file is created when it does not exist. The caller must
        close the connection (Close() and Dispose()).

    .PARAMETER DataSource
        Path of the SQLite database file.

    .EXAMPLE
        $connection = Open-PSBarDatabase -DataSource 'C:\ProgramData\PSBar\data\psbar.db'
        try { ... } finally { $connection.Close(); $connection.Dispose() }
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$DataSource
    )

    Assert-PSBarSqliteAvailable

    $connection = New-SQLiteConnection -DataSource $DataSource -ErrorAction Stop
    try {
        $null = Invoke-SqliteQuery -SQLiteConnection $connection -Query 'PRAGMA foreign_keys = ON;' -ErrorAction Stop
        $null = Invoke-SqliteQuery -SQLiteConnection $connection -Query 'PRAGMA busy_timeout = 5000;' -ErrorAction Stop
    }
    catch {
        $connection.Close()
        $connection.Dispose()
        throw
    }

    return $connection
}
