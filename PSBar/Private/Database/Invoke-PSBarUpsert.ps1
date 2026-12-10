function Invoke-PSBarUpsert {
    <#
    .SYNOPSIS
        Inserts or updates one catalog row and reports which of the two happened.

    .DESCRIPTION
        On an open connection (inside a transaction):
          1. check with a SELECT whether a row with this Id exists
          2. no row:   INSERT it                         -> 'Inserted'
          3. a row:    UPDATE it, but only when at least
                       one column differs                -> 'Updated' or 'Unchanged'

        The row is always changed in place: there is never a DELETE, so rows
        in other tables that refer to it (stock counts, deliveries) are not
        affected and the foreign keys have no objection. That is the
        difference with INSERT OR REPLACE, which deletes the row first.

        Why not INSERT ... ON CONFLICT(Id) DO UPDATE? That syntax needs
        SQLite 3.24 or newer. Under Windows PowerShell 5.1, PSSQLite loads an
        older System.Data.SQLite that rejects it ("near ON: syntax error").
        A separate INSERT or UPDATE works on every SQLite version and, inside
        the transaction, gives the same result.

        The SQL text is fixed per table; every value is a parameter.

    .PARAMETER SQLiteConnection
        The open connection of the transaction.

    .PARAMETER Table
        Location, Supplier, Product, ActivityType or Activity.

    .PARAMETER SqlParameters
        The column values of the row; must contain Id and every column of the
        table.

    .EXAMPLE
        Invoke-PSBarUpsert -SQLiteConnection $connection -Table Supplier -SqlParameters $values

        Returns 'Inserted', 'Updated' or 'Unchanged'.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$SQLiteConnection,

        [Parameter(Mandatory = $true)]
        [ValidateSet('Location', 'Supplier', 'Product', 'ActivityType', 'Activity')]
        [string]$Table,

        [Parameter(Mandatory = $true)]
        [hashtable]$SqlParameters
    )

    switch ($Table) {
        'Location' {
            $existsQuery = 'SELECT COUNT(*) FROM Location WHERE Id = @Id;'
            $insertQuery = 'INSERT INTO Location (Id, Name, HostName, Active) VALUES (@Id, @Name, @HostName, @Active);'
            $updateQuery = @'
UPDATE Location SET Name = @Name, HostName = @HostName, Active = @Active
WHERE Id = @Id
  AND (Name IS NOT @Name OR HostName IS NOT @HostName OR Active IS NOT @Active);
'@
        }
        'Supplier' {
            $existsQuery = 'SELECT COUNT(*) FROM Supplier WHERE Id = @Id;'
            $insertQuery = 'INSERT INTO Supplier (Id, Name, Email, LeadTimeDays, ReviewDays) VALUES (@Id, @Name, @Email, @LeadTimeDays, @ReviewDays);'
            $updateQuery = @'
UPDATE Supplier SET Name = @Name, Email = @Email, LeadTimeDays = @LeadTimeDays, ReviewDays = @ReviewDays
WHERE Id = @Id
  AND (Name IS NOT @Name OR Email IS NOT @Email
       OR LeadTimeDays IS NOT @LeadTimeDays OR ReviewDays IS NOT @ReviewDays);
'@
        }
        'Product' {
            $existsQuery = 'SELECT COUNT(*) FROM Product WHERE Id = @Id;'
            $insertQuery = @'
INSERT INTO Product (Id, Name, Category, SupplierId, PackSize, MinStock, Active, UpdatedUtc)
VALUES (@Id, @Name, @Category, @SupplierId, @PackSize, @MinStock, @Active, @UpdatedUtc);
'@
            $updateQuery = @'
UPDATE Product SET Name = @Name, Category = @Category, SupplierId = @SupplierId,
       PackSize = @PackSize, MinStock = @MinStock, Active = @Active, UpdatedUtc = @UpdatedUtc
WHERE Id = @Id
  AND (Name IS NOT @Name OR Category IS NOT @Category OR SupplierId IS NOT @SupplierId
       OR PackSize IS NOT @PackSize OR MinStock IS NOT @MinStock
       OR Active IS NOT @Active OR UpdatedUtc IS NOT @UpdatedUtc);
'@
        }
        'ActivityType' {
            $existsQuery = 'SELECT COUNT(*) FROM ActivityType WHERE Id = @Id;'
            $insertQuery = 'INSERT INTO ActivityType (Id, Name, DefaultFactor) VALUES (@Id, @Name, @DefaultFactor);'
            $updateQuery = @'
UPDATE ActivityType SET Name = @Name, DefaultFactor = @DefaultFactor
WHERE Id = @Id
  AND (Name IS NOT @Name OR DefaultFactor IS NOT @DefaultFactor);
'@
        }
        'Activity' {
            $existsQuery = 'SELECT COUNT(*) FROM Activity WHERE Id = @Id;'
            $insertQuery = @'
INSERT INTO Activity (Id, ActivityTypeId, LocationId, Name, StartUtc, EndUtc, Notes)
VALUES (@Id, @ActivityTypeId, @LocationId, @Name, @StartUtc, @EndUtc, @Notes);
'@
            $updateQuery = @'
UPDATE Activity SET ActivityTypeId = @ActivityTypeId, LocationId = @LocationId, Name = @Name,
       StartUtc = @StartUtc, EndUtc = @EndUtc, Notes = @Notes
WHERE Id = @Id
  AND (ActivityTypeId IS NOT @ActivityTypeId OR LocationId IS NOT @LocationId OR Name IS NOT @Name
       OR StartUtc IS NOT @StartUtc OR EndUtc IS NOT @EndUtc OR Notes IS NOT @Notes);
'@
        }
    }

    $existed = [int](Invoke-PSBarQuery -SQLiteConnection $SQLiteConnection -As Scalar `
            -Query $existsQuery -SqlParameters @{ Id = $SqlParameters.Id }) -gt 0

    if (-not $existed) {
        $null = Invoke-PSBarQuery -SQLiteConnection $SQLiteConnection -As NonQuery -Query $insertQuery -SqlParameters $SqlParameters
        return 'Inserted'
    }

    # The WHERE clause skips a row whose values are all the same, so the
    # number of changed rows tells Updated from Unchanged.
    $changedRows = [int](Invoke-PSBarQuery -SQLiteConnection $SQLiteConnection -As NonQuery `
            -Query $updateQuery -SqlParameters $SqlParameters)
    if ($changedRows -gt 0) {
        return 'Updated'
    }
    return 'Unchanged'
}
