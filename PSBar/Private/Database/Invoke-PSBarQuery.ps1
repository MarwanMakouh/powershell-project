function Invoke-PSBarQuery {
    <#
    .SYNOPSIS
        Runs a parameterized SQL query on the PSBar database.

    .DESCRIPTION
        The only way PSBar code talks to SQLite. Values are always passed as
        parameters (@Name in the query, SqlParameters @{ Name = ... }), never
        concatenated into the query text.

        Without -SQLiteConnection a new connection is opened (with
        foreign_keys and busy_timeout set, see Open-PSBarDatabase) and closed
        afterwards. With -SQLiteConnection the given connection is used and
        left open, for example inside Invoke-PSBarTransaction.

        Result per -As:
          Rows      one object per row (default)
          Scalar    the first column of the first row
          NonQuery  the number of changed rows

        On an error the failure is logged with Write-PSBarLog and thrown again
        with a message that names the query. Parameter values are never put in
        the message or the log: they can contain personal data.

    .PARAMETER Query
        The SQL statement(s), with @Name placeholders for values.

    .PARAMETER SqlParameters
        Values for the placeholders, for example @{ Id = $id }.

    .PARAMETER As
        Rows, Scalar or NonQuery. Default: Rows.

    .PARAMETER DataSource
        Path of the database. Default: psbar.db in DataPath from the
        configuration. Ignored when -SQLiteConnection is given.

    .PARAMETER SQLiteConnection
        An open connection to use, for example inside a transaction.

    .EXAMPLE
        Invoke-PSBarQuery -Query 'SELECT Name FROM Product WHERE Id = @Id' -SqlParameters @{ Id = $productId }

        Returns the matching rows.

    .EXAMPLE
        Invoke-PSBarQuery -Query 'SELECT COUNT(*) FROM Product' -As Scalar

        Returns the number of products.
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Query,

        [hashtable]$SqlParameters = @{},

        [ValidateSet('Rows', 'Scalar', 'NonQuery')]
        [string]$As = 'Rows',

        [ValidateNotNullOrEmpty()]
        [string]$DataSource,

        # [object] instead of [System.Data.SQLite.SQLiteConnection]: that type
        # only exists when PSSQLite is loaded, and the function must still
        # give a clear error when it is not.
        [ValidateNotNull()]
        [object]$SQLiteConnection
    )

    Assert-PSBarSqliteAvailable

    # Short, single-line version of the query for messages. It contains only
    # the placeholders, never the parameter values.
    $queryText = ($Query -replace '\s+', ' ').Trim()
    if ($queryText.Length -gt 200) {
        $queryText = $queryText.Substring(0, 200) + '...'
    }

    $ownsConnection = -not $PSBoundParameters.ContainsKey('SQLiteConnection')
    $connection = $SQLiteConnection
    try {
        if ($ownsConnection) {
            if (-not $PSBoundParameters.ContainsKey('DataSource')) {
                $DataSource = Get-PSBarDatabasePath
            }
            $connection = Open-PSBarDatabase -DataSource $DataSource
        }

        $sqliteArguments = @{
            SQLiteConnection = $connection
            Query            = $Query
            ErrorAction      = 'Stop'
        }
        if ($SqlParameters.Count -gt 0) {
            $sqliteArguments.SqlParameters = $SqlParameters
        }

        switch ($As) {
            'Rows' {
                Invoke-SqliteQuery @sqliteArguments -As PSObject
            }
            'Scalar' {
                Invoke-SqliteQuery @sqliteArguments -As SingleValue
            }
            'NonQuery' {
                $null = Invoke-SqliteQuery @sqliteArguments
                # changes() returns the rows changed by the last statement on
                # this connection.
                Invoke-SqliteQuery -SQLiteConnection $connection -Query 'SELECT changes();' -As SingleValue -ErrorAction Stop
            }
        }
    }
    catch {
        $message = "Database query failed: $queryText. $($_.Exception.Message)"
        Write-PSBarLog -Message $message -Level Error
        throw (New-Object -TypeName System.Exception -ArgumentList $message, $_.Exception)
    }
    finally {
        if ($ownsConnection -and ($null -ne $connection)) {
            $connection.Close()
            $connection.Dispose()
        }
    }
}
