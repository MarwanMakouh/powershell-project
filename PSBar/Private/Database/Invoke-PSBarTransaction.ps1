function Invoke-PSBarTransaction {
    <#
    .SYNOPSIS
        Runs a script block inside one SQLite transaction.

    .DESCRIPTION
        Opens one connection (with foreign_keys and busy_timeout set), starts
        a transaction, and runs the script block with the open connection as
        its first argument. Queries in the script block must use that
        connection: Invoke-PSBarQuery -SQLiteConnection $connection.

        - script block succeeds: COMMIT, and its output is returned
        - script block fails:    ROLLBACK, and the error is thrown again
        - always:                the connection is closed (finally block)

        Inside the script block every error counts, also a non-terminating
        one: ErrorActionPreference is Stop.

        BEGIN IMMEDIATE takes the write lock at the start of the transaction,
        so two writers wait for each other (busy_timeout) instead of failing
        halfway.

    .PARAMETER ScriptBlock
        The work to do. Receives the open connection as first argument.

    .PARAMETER DataSource
        Path of the database. Default: psbar.db in DataPath from the
        configuration.

    .EXAMPLE
        Invoke-PSBarTransaction -ScriptBlock {
            param ($connection)
            Invoke-PSBarQuery -SQLiteConnection $connection -As NonQuery -Query 'INSERT INTO Location (Id, Name, HostName) VALUES (@Id, @Name, @HostName)' -SqlParameters @{ Id = [guid]::NewGuid().ToString(); Name = 'Cafetaria'; HostName = 'PSBAR-CAFE' }
            Invoke-PSBarQuery -SQLiteConnection $connection -As NonQuery -Query 'UPDATE Location SET Active = 1'
        }

        Both statements are saved, or neither.
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [scriptblock]$ScriptBlock,

        [ValidateNotNullOrEmpty()]
        [string]$DataSource
    )

    Assert-PSBarSqliteAvailable

    if (-not $PSBoundParameters.ContainsKey('DataSource')) {
        $DataSource = Get-PSBarDatabasePath
    }

    $connection         = $null
    $transactionStarted = $false
    try {
        $connection = Open-PSBarDatabase -DataSource $DataSource
        $null = Invoke-PSBarQuery -SQLiteConnection $connection -Query 'BEGIN IMMEDIATE;' -As NonQuery
        $transactionStarted = $true

        $ErrorActionPreference = 'Stop'
        $transactionOutput = & $ScriptBlock $connection

        $null = Invoke-PSBarQuery -SQLiteConnection $connection -Query 'COMMIT;' -As NonQuery
        $transactionStarted = $false

        $transactionOutput
    }
    catch {
        $originalError = $_
        if ($transactionStarted) {
            try {
                $null = Invoke-PSBarQuery -SQLiteConnection $connection -Query 'ROLLBACK;' -As NonQuery
                Write-PSBarLog -Message "Transaction rolled back: $($originalError.Exception.Message)" -Level Warning
            }
            catch {
                Write-PSBarLog -Message "Rollback failed: $($_.Exception.Message)" -Level Error
            }
        }
        throw $originalError
    }
    finally {
        if ($null -ne $connection) {
            $connection.Close()
            $connection.Dispose()
        }
    }
}
