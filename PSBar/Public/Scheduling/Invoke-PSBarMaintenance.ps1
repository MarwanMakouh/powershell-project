function Invoke-PSBarMaintenance {
    <#
    .SYNOPSIS
        The nightly maintenance of one host: integrity check, backup and cleanup.

    .DESCRIPTION
        Runs on every host, the central host and the bar locations, as
        administrator: the scheduled task Maintenance starts it as SYSTEM.
        No PSBar role is checked, because SYSTEM is not in any AD group.

        The steps:

          a. Integrity  PRAGMA integrity_check on the database. Anything but
                        'ok' is Failed and logged as an Error.
          b. Backup     a consistent copy to
                        $env:ProgramData\PSBar\backup\psbar-<yyyyMMdd-HHmmss>.db
                        (UTC), made by SQLite itself (Backup-PSBarDatabase:
                        VACUUM INTO, or the Online Backup API on an older
                        SQLite). Never Copy-Item: copying an open SQLite file
                        can give a broken copy.
          c. Retention  backups older than BackupRetentionDays are removed,
                        but the newest three are always kept
          d. Logs       log files (psbar-*.log in LogPath) older than
                        BackupRetentionDays are removed
          e. RunLog     the result as JSON in
                        $env:ProgramData\PSBar\runs\last-maintenance.json

        A step that fails does not stop the next one, with one exception: when
        the integrity check fails, no backup is made and no old backup is
        removed. A backup of a damaged database is worth little, and removing
        the old ones would push out the last good copies.

        Status: Failed when the integrity check, the backup or the JSON
        failed; CompletedWithWarnings when only the cleanup had a problem (or
        was skipped); otherwise Success. $LASTEXITCODE becomes 0, 1 or 2, as
        with Invoke-PSBarScheduledRun.

        Returns one PSBar.MaintenanceResult object with StartedUtc,
        DurationSeconds, Status, ExitCode, IntegrityOk, BackupPath,
        BackupSizeBytes, BackupMethod, BackupsRemoved, LogsRemoved and Steps.

    .EXAMPLE
        Invoke-PSBarMaintenance

        Checks the database of this host, makes a backup and cleans up.

    .EXAMPLE
        (Invoke-PSBarMaintenance).Steps | Format-Table Name, Status, Message -Wrap

        Runs the maintenance and shows the result of every step, for example
        why the cleanup had a warning.

    .NOTES
        Role:     None (SYSTEM is in no AD group); it needs administrator
                  rights.
        Runs on:  The central host or a bar location.
        Changes:  Makes a backup, removes old backups and log files,
                  writes runs\last-maintenance.json.

        Put a backup back with Restore-PSBarDatabase. Get-PSBarHostStatus
        and Test-PSBarEndpoint read the result from last-maintenance.json.

    .LINK
        about_PSBar
    #>
    [CmdletBinding()]
    [OutputType('PSBar.MaintenanceResult')]
    param ()

    if (-not (Test-PSBarAdministrator)) {
        throw 'Invoke-PSBarMaintenance needs administrator rights (the scheduled task runs it as SYSTEM).'
    }

    $isoFormat = 'yyyy-MM-ddTHH:mm:ssZ'
    $culture   = [Globalization.CultureInfo]::InvariantCulture
    $started   = [DateTime]::UtcNow
    $clock     = [Diagnostics.Stopwatch]::StartNew()
    $config    = Get-PSBarConfig -ErrorAction Stop
    $retention = [int]$config.BackupRetentionDays
    if ($retention -lt 1) { $retention = [int](Get-PSBarConfigDefault).BackupRetentionDays }
    $cutoff    = $started.AddDays(-$retention)
    $backupFolder = Join-Path -Path $env:ProgramData -ChildPath 'PSBar\backup'
    $steps  = New-Object -TypeName 'System.Collections.Generic.List[object]'
    # Filled by the steps; a hashtable is a reference, so a step can change it.
    $shared = @{ IntegrityOk = $false; BackupPath = $null; BackupSizeBytes = 0; BackupMethod = $null; BackupsRemoved = 0; LogsRemoved = 0 }
    Write-PSBarLog -Message 'Invoke-PSBarMaintenance: started.' -Level Info

    # One step in its own try/catch; the script block returns @{ Status; Message }.
    $runStep = {
        param ($Name, [scriptblock]$Action)
        $stepClock = [Diagnostics.Stopwatch]::StartNew()
        try {
            $outcome = & $Action
        }
        catch {
            $outcome = @{ Status = 'Failed'; Message = $_.Exception.Message }
        }
        $step = [PSCustomObject]@{
            Name = $Name; Status = $outcome.Status; Message = $outcome.Message
            DurationSeconds = [math]::Round($stepClock.Elapsed.TotalSeconds, 1)
        }
        $steps.Add($step)
        $level = 'Info'
        if ($step.Status -eq 'Failed') { $level = 'Error' }
        elseif ($step.Status -eq 'Warning') { $level = 'Warning' }
        Write-PSBarLog -Message "Invoke-PSBarMaintenance ${Name}: $($step.Status). $($step.Message)" -Level $level
    }

    # --- a. Integrity check ----------------------------------------------------------------
    & $runStep 'Integrity' {
        $rows  = @(Invoke-PSBarQuery -Query 'PRAGMA integrity_check;' -ErrorAction Stop)
        # One column; its name is the name of the pragma.
        $lines = @($rows | ForEach-Object { [string]@($_.PSObject.Properties)[0].Value })
        if (($lines.Count -eq 1) -and ($lines[0] -eq 'ok')) {
            $shared.IntegrityOk = $true
            return @{ Status = 'Success'; Message = 'ok' }
        }
        @{ Status = 'Failed'; Message = "The database is damaged: $(@($lines | Select-Object -First 10) -join ' | ')" }
    }

    # --- b. Backup, and c. retention: only for a healthy database ---------------------------------
    if ($shared.IntegrityOk) {
        & $runStep 'Backup' {
            $target = Join-Path -Path $backupFolder -ChildPath ('psbar-{0}.db' -f $started.ToString('yyyyMMdd-HHmmss', $culture))
            # Two runs in the same second (by hand, right after the task) get a number.
            for ($number = 2; Test-Path -LiteralPath $target; $number++) {
                $target = Join-Path -Path $backupFolder -ChildPath ('psbar-{0}-{1}.db' -f $started.ToString('yyyyMMdd-HHmmss', $culture), $number)
            }
            $backup = Backup-PSBarDatabase -Destination $target -ErrorAction Stop
            $shared.BackupPath      = $backup.Path
            $shared.BackupSizeBytes = $backup.SizeBytes
            $shared.BackupMethod    = $backup.Method
            @{ Status = 'Success'; Message = "$($backup.Path) ($($backup.SizeBytes) bytes, $($backup.Method))." }
        }

        & $runStep 'Retention' {
            $backups = @(Get-ChildItem -LiteralPath $backupFolder -Filter 'psbar-*.db' -File -ErrorAction Stop |
                         Sort-Object -Property LastWriteTimeUtc -Descending)
            # The newest three always stay, whatever their age.
            $old = @($backups | Select-Object -Skip 3 | Where-Object { $_.LastWriteTimeUtc -lt $cutoff })
            $failed = 0
            foreach ($file in $old) {
                try {
                    Remove-Item -LiteralPath $file.FullName -Force -ErrorAction Stop
                    $shared.BackupsRemoved++
                }
                catch {
                    $failed++
                }
            }
            $status = 'Success'
            if ($failed -gt 0) { $status = 'Warning' }
            @{ Status = $status; Message = "$($shared.BackupsRemoved) backup(s) older than $retention day(s) removed, $($backups.Count - $shared.BackupsRemoved) kept$(if ($failed) { ", $failed could not be removed" })." }
        }
    }
    else {
        & $runStep 'Backup' { @{ Status = 'Skipped'; Message = 'No backup of a damaged database.' } }
        & $runStep 'Retention' { @{ Status = 'Skipped'; Message = 'No backups removed while the database is damaged: the old ones may be the last good copies.' } }
    }

    # --- d. Old log files -------------------------------------------------------------------------
    & $runStep 'Logs' {
        $logFolder = [string]$config.LogPath
        if (-not (Test-Path -LiteralPath $logFolder -PathType Container)) {
            return @{ Status = 'Success'; Message = "No log folder ($logFolder)." }
        }
        $old = @(Get-ChildItem -LiteralPath $logFolder -Filter 'psbar-*.log' -File -ErrorAction Stop |
                 Where-Object { $_.LastWriteTimeUtc -lt $cutoff })
        $failed = 0
        foreach ($file in $old) {
            try {
                Remove-Item -LiteralPath $file.FullName -Force -ErrorAction Stop
                $shared.LogsRemoved++
            }
            catch {
                $failed++
            }
        }
        $status = 'Success'
        if ($failed -gt 0) { $status = 'Warning' }
        @{ Status = $status; Message = "$($shared.LogsRemoved) log file(s) older than $retention day(s) removed$(if ($failed) { ", $failed could not be removed" })." }
    }

    # --- Overall status -----------------------------------------------------------------------------
    $buildResult = {
        $failed = @($steps | Where-Object { ($_.Status -eq 'Failed') -or (($_.Name -eq 'Backup') -and ($_.Status -eq 'Skipped')) })
        $overall = 'Success'
        if ($failed.Count -gt 0) { $overall = 'Failed' }
        elseif (@($steps | Where-Object { @('Warning', 'Skipped') -contains $_.Status }).Count -gt 0) { $overall = 'CompletedWithWarnings' }
        $exitCode = 0
        if ($overall -eq 'CompletedWithWarnings') { $exitCode = 1 }
        elseif ($overall -eq 'Failed') { $exitCode = 2 }
        $backupUtc = $null
        if ($shared.BackupPath) { $backupUtc = $started.ToString($isoFormat, $culture) }
        [PSCustomObject]@{
            PSTypeName      = 'PSBar.MaintenanceResult'
            StartedUtc      = $started.ToString($isoFormat, $culture)
            DurationSeconds = [math]::Round($clock.Elapsed.TotalSeconds, 1)
            Status          = $overall
            ExitCode        = $exitCode
            HostName        = $env:COMPUTERNAME
            IntegrityOk     = $shared.IntegrityOk
            BackupPath      = $shared.BackupPath
            BackupUtc       = $backupUtc
            BackupSizeBytes = $shared.BackupSizeBytes
            BackupMethod    = $shared.BackupMethod
            BackupsRemoved  = $shared.BackupsRemoved
            LogsRemoved     = $shared.LogsRemoved
            Steps           = $steps.ToArray()
        }
    }

    # --- e. Result as JSON ----------------------------------------------------------------------------
    & $runStep 'RunLog' {
        $runsFolder = Join-Path -Path $env:ProgramData -ChildPath 'PSBar\runs'
        if (-not (Test-Path -LiteralPath $runsFolder -PathType Container)) {
            $null = New-Item -Path $runsFolder -ItemType Directory -Force -ErrorAction Stop
        }
        $file = Join-Path -Path $runsFolder -ChildPath 'last-maintenance.json'
        $json = (& $buildResult) | ConvertTo-Json -Depth 5
        [IO.File]::WriteAllText($file, $json, (New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $false))
        @{ Status = 'Success'; Message = "Written to $file." }
    }

    $result = & $buildResult
    $level = 'Info'
    if ($result.Status -eq 'Failed') { $level = 'Error' }
    elseif ($result.Status -eq 'CompletedWithWarnings') { $level = 'Warning' }
    Write-PSBarLog -Message "Invoke-PSBarMaintenance: $($result.Status) in $($result.DurationSeconds) s." -Level $level

    # For the script of the scheduled task: exit $LASTEXITCODE.
    $global:LASTEXITCODE = $result.ExitCode
    $result
}
