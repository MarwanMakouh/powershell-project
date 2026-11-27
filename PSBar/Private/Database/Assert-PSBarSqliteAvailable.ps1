function Assert-PSBarSqliteAvailable {
    <#
    .SYNOPSIS
        Throws a clear error when PSSQLite is not loaded.

    .DESCRIPTION
        The module loads without PSSQLite (see Test-PSBarDependency). Every
        database function calls this first, so the user gets an explanation
        instead of "Invoke-SqliteQuery is not recognized".

    .EXAMPLE
        Assert-PSBarSqliteAvailable
    #>
    [CmdletBinding()]
    param ()

    if (-not $script:PSBarSqliteAvailable) {
        throw ("PSBar: PSSQLite is not available, so the database cannot be used. " +
               "Install it with 'Install-Module -Name PSSQLite -Scope AllUsers' and import PSBar again.")
    }
}
