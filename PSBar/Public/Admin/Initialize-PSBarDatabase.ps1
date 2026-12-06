function Initialize-PSBarDatabase {
    <#
    .SYNOPSIS
        Creates the PSBar database or brings it up to date.

    .DESCRIPTION
        Creates the data folder and the database when they do not exist, and
        applies the missing schema migrations with Update-PSBarSchema.

        Idempotent: running it again on an up-to-date database changes
        nothing and only confirms the current state.

        Returns one object with:
          Path               full path of the database
          SchemaVersion      schema version after the run
          Created            $true when the database was new
          AppliedMigrations  names of the migrations applied in this run

    .PARAMETER Path
        Path of the database. Default: psbar.db in DataPath from the
        configuration.

    .EXAMPLE
        Initialize-PSBarDatabase

        Creates or updates the database from the configuration.

    .EXAMPLE
        Initialize-PSBarDatabase -Path 'C:\Temp\psbar-test.db' -WhatIf

        Shows what would be created, without creating anything.

    .NOTES
        Role:     None is checked; it needs write access to the data
                  folder.
        Runs on:  The central host or a bar location.
        Changes:  The database file and its schema (migrations in
                  PSBar\Data\schema).

        Install-PSBar runs it on the bar locations and Initialize-
        PSBarCentral on the central host, so by hand it is mostly needed
        after Restore-PSBarDatabase put back a backup with an older
        schema.

    .LINK
        about_PSBar
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([pscustomobject])]
    param (
        [ValidateNotNullOrEmpty()]
        [string]$Path
    )

    Assert-PSBarSqliteAvailable

    if (-not $PSBoundParameters.ContainsKey('Path')) {
        $Path = Get-PSBarDatabasePath
    }
    # Full path, so the result and the log show exactly which file was used.
    $Path = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)

    $created = -not (Test-Path -Path $Path -PathType Leaf)
    if ($created) {
        if (-not $PSCmdlet.ShouldProcess($Path, 'Create PSBar database')) {
            return
        }
        $folder = Split-Path -Path $Path -Parent
        if (-not (Test-Path -Path $folder -PathType Container)) {
            $null = New-Item -Path $folder -ItemType Directory -Force -Confirm:$false -ErrorAction Stop
            Write-Verbose "Created data folder '$folder'."
        }
    }

    try {
        # Opening the database in Update-PSBarSchema creates the file.
        $applied = @(Update-PSBarSchema -DataSource $Path)
        if ($WhatIfPreference) {
            return
        }
        $schemaVersion = [int](Invoke-PSBarQuery -DataSource $Path -Query 'SELECT COALESCE(MAX(Version), 0) FROM SchemaVersion;' -As Scalar)
    }
    catch {
        Write-PSBarLog -Message "Initializing database '$Path' failed: $($_.Exception.Message)" -Level Error
        throw
    }

    $appliedNames = @($applied | ForEach-Object { $_.Name })
    if ($created) {
        Write-PSBarLog -Message "Created database '$Path' at schema version $schemaVersion." -Level Info
    }
    elseif ($appliedNames.Count -gt 0) {
        Write-PSBarLog -Message "Updated database '$Path' to schema version $schemaVersion ($($appliedNames -join ', '))." -Level Info
    }
    else {
        Write-PSBarLog -Message "Database '$Path' is up to date at schema version $schemaVersion." -Level Info
    }

    [PSCustomObject]@{
        Path              = $Path
        SchemaVersion     = $schemaVersion
        Created           = $created
        AppliedMigrations = $appliedNames
    }
}
