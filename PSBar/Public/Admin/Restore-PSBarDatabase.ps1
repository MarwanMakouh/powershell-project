function Restore-PSBarDatabase {
    <#
    .SYNOPSIS
        Puts a backup of the database back.

    .DESCRIPTION
        Needs the Admin role. Replaces the contents of the database of this
        host with a backup made by Invoke-PSBarMaintenance:

          1. checks the backup: it must exist and pass PRAGMA integrity_check
          2. makes a backup of the current database first, as
             psbar-<yyyyMMdd-HHmmss>-before-restore.db in the backup folder,
             so the restore itself can be undone
          3. copies the backup into the database with the SQLite Online
             Backup API (SQLiteConnection.BackupDatabase): SQLite writes the
             pages itself, under a lock, instead of the file being replaced
             while a connection may be open
          4. checks the result with PRAGMA integrity_check

        Everything that was written after the backup is lost, also data that
        was not synchronized yet. That is why ConfirmImpact is High: it asks
        for confirmation unless -Confirm:$false is given. Supports -WhatIf.

        A backup with an older schema version is put back as it is; run
        Initialize-PSBarDatabase afterwards to bring the schema up to date.

        Returns one object with DatabasePath, RestoredFrom, SafetyBackup and
        SchemaVersion.

    .PARAMETER BackupPath
        The backup file to put back.

    .PARAMETER Latest
        Put back the newest backup in $env:ProgramData\PSBar\backup.

    .EXAMPLE
        Restore-PSBarDatabase -Latest

        Asks for confirmation, then puts back the newest backup.

    .EXAMPLE
        Restore-PSBarDatabase -BackupPath 'C:\ProgramData\PSBar\backup\psbar-20261201-033000.db' -Confirm:$false

        Puts back the backup of 1 December without asking.

    .NOTES
        Role:     Admin.
        Runs on:  The central host or a bar location.
        Changes:  The contents of the database of this host (a safety
                  backup is made first).

        On a bar location, rows that were synchronized after the backup
        become open again in the restored database. The next Sync-
        PSBarData sends them again; the central host already has them
        (same Id), ignores them and confirms them.

    .LINK
        about_PSBar
    #>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High', DefaultParameterSetName = 'Path')]
    [OutputType([PSCustomObject])]
    param (
        [Parameter(Mandatory = $true, ParameterSetName = 'Path')]
        [ValidateScript({
                if (-not (Test-Path -LiteralPath $_ -PathType Leaf)) { throw "The backup file '$_' does not exist." }
                $true
            })]
        [string]$BackupPath,

        [Parameter(Mandatory = $true, ParameterSetName = 'Latest')]
        [switch]$Latest
    )

    Assert-PSBarPermission -Role Admin
    Assert-PSBarSqliteAvailable

    $backupFolder = Join-Path -Path $env:ProgramData -ChildPath 'PSBar\backup'
    if ($Latest) {
        $newest = Get-ChildItem -LiteralPath $backupFolder -Filter 'psbar-*.db' -File -ErrorAction SilentlyContinue |
            Sort-Object -Property LastWriteTimeUtc -Descending | Select-Object -First 1
        if ($null -eq $newest) { throw "There is no backup in $backupFolder." }
        $BackupPath = $newest.FullName
    }
    $BackupPath   = (Resolve-Path -LiteralPath $BackupPath -ErrorAction Stop).ProviderPath
    $databasePath = Get-PSBarDatabasePath

    # --- 1. The backup must be a healthy SQLite database ---
    try {
        $check = @(Invoke-PSBarQuery -DataSource $BackupPath -Query 'PRAGMA integrity_check;' -ErrorAction Stop |
                   ForEach-Object { [string]@($_.PSObject.Properties)[0].Value })
    }
    catch {
        throw "The backup $BackupPath cannot be read as a SQLite database: $($_.Exception.Message)"
    }
    if (($check.Count -ne 1) -or ($check[0] -ne 'ok')) {
        throw "The backup $BackupPath is damaged, so it was not put back: $($check -join ' | ')"
    }

    if (-not $PSCmdlet.ShouldProcess($databasePath, "Replace the database with the backup $BackupPath (everything written after that backup is lost)")) {
        return
    }

    # --- 2. A backup of the current database first ---
    $safety = $null
    if (Test-Path -LiteralPath $databasePath -PathType Leaf) {
        $safetyPath = Join-Path -Path $backupFolder -ChildPath ('psbar-{0}-before-restore.db' -f [DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss', [Globalization.CultureInfo]::InvariantCulture))
        $safety = (Backup-PSBarDatabase -Destination $safetyPath -DataSource $databasePath -ErrorAction Stop).Path
    }

    # --- 3. The backup into the database, page by page, by SQLite itself ---
    $source = Open-PSBarDatabase -DataSource $BackupPath
    try {
        $target = Open-PSBarDatabase -DataSource $databasePath
        try {
            $source.BackupDatabase($target, 'main', 'main', -1, $null, 0)
        }
        finally {
            $target.Close()
            $target.Dispose()
        }
    }
    catch {
        throw "Putting back $BackupPath failed: $($_.Exception.Message) The database before the restore is in $safety."
    }
    finally {
        $source.Close()
        $source.Dispose()
    }

    # --- 4. Check the result ---
    $after = @(Invoke-PSBarQuery -Query 'PRAGMA integrity_check;' -ErrorAction Stop | ForEach-Object { [string]@($_.PSObject.Properties)[0].Value })
    if (($after.Count -ne 1) -or ($after[0] -ne 'ok')) {
        throw "After the restore the database is not healthy: $($after -join ' | '). The database before the restore is in $safety."
    }
    $schema = [int](Invoke-PSBarQuery -Query 'SELECT COALESCE(MAX(Version), 0) FROM SchemaVersion;' -As Scalar -ErrorAction Stop)

    Write-PSBarLog -Message "Restored the database $databasePath from $BackupPath; the previous database is in $safety." -Level Warning
    [PSCustomObject]@{
        DatabasePath  = $databasePath
        RestoredFrom  = $BackupPath
        SafetyBackup  = $safety
        SchemaVersion = $schema
    }
}
