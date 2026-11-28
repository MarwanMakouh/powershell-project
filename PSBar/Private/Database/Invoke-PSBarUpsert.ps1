function Invoke-PSBarUpsert {
    <#
    .SYNOPSIS
        Inserts or updates one row and reports which of the two happened.

    .DESCRIPTION
        Runs an INSERT ... ON CONFLICT(Id) DO UPDATE ... WHERE <something
        changed> statement on an open connection (inside a transaction) and
        returns:
          Inserted   the row did not exist yet
          Updated    the row existed and at least one column changed
          Unchanged  the row existed with exactly the same values

        Whether the row existed is checked first with a SELECT on the Id. The
        number of changed rows of the upsert then tells Updated from
        Unchanged: the WHERE clause of DO UPDATE skips rows that did not
        change.

    .PARAMETER SQLiteConnection
        The open connection of the transaction.

    .PARAMETER Table
        Location, Supplier or Product.

    .PARAMETER Query
        The upsert statement, with @Id among its parameters.

    .PARAMETER SqlParameters
        The values for the statement; must contain Id.

    .EXAMPLE
        Invoke-PSBarUpsert -SQLiteConnection $connection -Table Supplier -Query $supplierUpsert -SqlParameters $values

        Returns 'Inserted', 'Updated' or 'Unchanged'.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$SQLiteConnection,

        [Parameter(Mandatory = $true)]
        [ValidateSet('Location', 'Supplier', 'Product')]
        [string]$Table,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Query,

        [Parameter(Mandatory = $true)]
        [hashtable]$SqlParameters
    )

    # Fixed queries per table: no table name is ever built into SQL text.
    switch ($Table) {
        'Location' { $existsQuery = 'SELECT COUNT(*) FROM Location WHERE Id = @Id;' }
        'Supplier' { $existsQuery = 'SELECT COUNT(*) FROM Supplier WHERE Id = @Id;' }
        'Product'  { $existsQuery = 'SELECT COUNT(*) FROM Product WHERE Id = @Id;' }
    }

    $existed = [int](Invoke-PSBarQuery -SQLiteConnection $SQLiteConnection -As Scalar `
            -Query $existsQuery -SqlParameters @{ Id = $SqlParameters.Id }) -gt 0
    $changedRows = [int](Invoke-PSBarQuery -SQLiteConnection $SQLiteConnection -As NonQuery `
            -Query $Query -SqlParameters $SqlParameters)

    if (-not $existed) {
        return 'Inserted'
    }
    if ($changedRows -gt 0) {
        return 'Updated'
    }
    return 'Unchanged'
}
