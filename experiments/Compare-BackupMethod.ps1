#Requires -Version 5.1
<#
.SYNOPSIS
    Compares Copy-Item with VACUUM INTO (and the SQLite Online Backup API) as a
    backup of a SQLite database while another process writes to it.

.DESCRIPTION
    Per iteration (default 20):

      1. a new database with a starting set of rows
      2. a second PowerShell process starts writing: transactions that insert,
         update and delete rows, without a pause, until it is told to stop
      3. while it writes, three copies are made one after the other:
           CopyItem    Copy-Item of the database file
           VacuumInto  VACUUM INTO 'copy.db' (needs SQLite 3.27 or newer;
                       recorded as not supported on an older SQLite)
           BackupApi   SQLiteConnection.BackupDatabase, the Online Backup API
      4. the writer stops; every copy is opened and checked with
         PRAGMA integrity_check, and its rows are counted

    A copy that cannot be opened, or whose integrity_check is not 'ok', counts
    as broken. A broken copy is an expected result of this experiment, not an
    error of the script: the errors SQLite gives for it are caught, counted
    and saved in the JSON (Integrity and Error per copy), without red text on
    the screen. The summary splits them into copies that could not be opened
    (CopiesUnreadable) and copies that opened but failed integrity_check
    (CopiesFailedIntegrity). Windows PowerShell 5.1 loads SQLite 3.8.8.3 with PSSQLite, which
    has no VACUUM INTO; PowerShell 7 loads SQLite 3.30.1, which has it. Run the
    script in both to see the difference.

.PARAMETER Iterations
    Number of repetitions. Default: 20.

.PARAMETER WriteSeconds
    How long the writer has been writing before the first copy is made, in
    seconds. Default: 2.

.PARAMETER PSSQLitePath
    Path of PSSQLite.psd1. Default: PSBar\vendor\PSSQLite\1.1.0 in this
    repository.

.PARAMETER Role
    Internal: 'Writer' when the script runs as the writing process.

.PARAMETER Path
    Internal (writer): the database to write to.

.PARAMETER StopFile
    Internal (writer): the writer stops when this file exists.

.EXAMPLE
    .\experiments\Compare-BackupMethod.ps1

    20 iterations with the three methods.

.EXAMPLE
    pwsh -NoProfile -File .\experiments\Compare-BackupMethod.ps1 -Iterations 50

    50 iterations in PowerShell 7, where VACUUM INTO is available.
#>
[CmdletBinding()]
param (
    [ValidateRange(1, 1000)]
    [int]$Iterations = 20,

    [ValidateRange(0, 60)]
    [int]$WriteSeconds = 2,

    [ValidateNotNullOrEmpty()]
    [string]$PSSQLitePath = (Join-Path -Path $PSScriptRoot -ChildPath '..\PSBar\vendor\PSSQLite\1.1.0\PSSQLite.psd1'),

    [ValidateSet('Main', 'Writer')]
    [string]$Role = 'Main',

    [string]$Path,

    [string]$StopFile
)

$ErrorActionPreference = 'Stop'

# =========================================================================================
# Writer: runs in its own process until StopFile exists.
# =========================================================================================
if ($Role -eq 'Writer') {
    Import-Module -Name $PSSQLitePath -Force
    $connection = New-SQLiteConnection -DataSource $Path
    $random = New-Object -TypeName System.Random
    try {
        $command = $connection.CreateCommand()
        $command.CommandText = 'PRAGMA busy_timeout = 5000;'
        $null = $command.ExecuteNonQuery()
        while (-not (Test-Path -Path $StopFile)) {
            $transaction = $connection.BeginTransaction()
            $command.Transaction = $transaction
            # Insert rows with a payload of about 1 KB, so pages fill and split.
            $command.CommandText = 'INSERT INTO Item (Id, Payload, Number) VALUES (@Id, @Payload, @Number)'
            $command.Parameters.Clear()
            $null = $command.Parameters.AddWithValue('@Id', '')
            $null = $command.Parameters.AddWithValue('@Payload', '')
            $null = $command.Parameters.AddWithValue('@Number', 0)
            for ($i = 0; $i -lt 200; $i++) {
                $command.Parameters['@Id'].Value      = [guid]::NewGuid().ToString()
                $command.Parameters['@Payload'].Value = 'x' * (500 + $random.Next(1000))
                $command.Parameters['@Number'].Value  = $random.Next(1000000)
                $null = $command.ExecuteNonQuery()
            }
            $command.Parameters.Clear()
            # Change and remove existing rows, so pages are rewritten and freed.
            $command.CommandText = 'UPDATE Item SET Number = Number + 1 WHERE Number % 7 = 0'
            $null = $command.ExecuteNonQuery()
            $command.CommandText = 'DELETE FROM Item WHERE Number % 11 = 0'
            $null = $command.ExecuteNonQuery()
            $transaction.Commit()
        }
    }
    finally {
        $connection.Close(); $connection.Dispose()
    }
    return
}

# =========================================================================================
# Main
# =========================================================================================
function Get-ExperimentEnvironment {
    [CmdletBinding()]
    param ()
    [ordered]@{
        RunUtc         = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
        PSVersion      = $PSVersionTable.PSVersion.ToString()
        PSEdition      = [string]$PSVersionTable.PSEdition
        OS             = [Environment]::OSVersion.VersionString
        Clr            = [Environment]::Version.ToString()
        Is64BitProcess = [Environment]::Is64BitProcess
    }
}

function Save-ExperimentResult {
    [CmdletBinding()]
    param ([string]$Name, $Data)
    $folder = Join-Path -Path $PSScriptRoot -ChildPath 'results'
    $null = New-Item -Path $folder -ItemType Directory -Force
    $stamp = [DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss')
    $file  = Join-Path -Path $folder -ChildPath ('{0}-{1}-{2}.json' -f $Name, $PSVersionTable.PSEdition, $stamp)
    $Data | ConvertTo-Json -Depth 8 | Set-Content -Path $file -Encoding UTF8
    $file
}

# Opens a copy and returns its integrity_check result and row count. A broken
# copy is an expected outcome: its error is caught and returned, never shown.
# -ErrorAction Stop is needed on every Invoke-SqliteQuery: PSSQLite reports an
# SQL error with Write-Error, and the ErrorActionPreference of this script does
# not reach into another module, so without it the error would be printed in
# red and the catch block would never see it.
function Test-Copy {
    [CmdletBinding()]
    param ([string]$CopyPath)
    if (-not (Test-Path -Path $CopyPath)) { return @{ Integrity = 'no file'; Rows = $null; Ok = $false; Unreadable = $true } }
    try {
        $integrity = @(Invoke-SqliteQuery -DataSource $CopyPath -Query 'PRAGMA integrity_check' -As SingleValue -ErrorAction Stop 2>$null) -join ' | '
    }
    catch {
        return @{ Integrity = 'cannot open: ' + $_.Exception.Message; Rows = $null; Ok = $false; Unreadable = $true }
    }
    if ($integrity -ne 'ok') {
        return @{ Integrity = $integrity; Rows = $null; Ok = $false; Unreadable = $false }
    }
    try {
        $rows = [int](Invoke-SqliteQuery -DataSource $CopyPath -Query 'SELECT COUNT(*) FROM Item' -As SingleValue -ErrorAction Stop 2>$null)
        return @{ Integrity = $integrity; Rows = $rows; Ok = $true; Unreadable = $false }
    }
    catch {
        return @{ Integrity = 'ok, but reading failed: ' + $_.Exception.Message; Rows = $null; Ok = $false; Unreadable = $false }
    }
}

$PSSQLitePath = (Resolve-Path -Path $PSSQLitePath).Path
Import-Module -Name $PSSQLitePath -Force
$exe    = (Get-Process -Id $PID).Path
$folder = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath ('psbar-exp-' + [guid]::NewGuid().ToString('N'))
$null = New-Item -Path $folder -ItemType Directory -Force

$sqliteVersion = [string](Invoke-SqliteQuery -DataSource (Join-Path -Path $folder -ChildPath 'version.db') -Query 'SELECT sqlite_version()' -As SingleValue)
$versionParts  = $sqliteVersion.Split('.')
$hasVacuumInto = ([int]$versionParts[0] -gt 3) -or (([int]$versionParts[0] -eq 3) -and ([int]$versionParts[1] -ge 27))

$iterationsData = New-Object -TypeName 'System.Collections.Generic.List[object]'
for ($n = 1; $n -le $Iterations; $n++) {
    Write-Progress -Activity 'Compare-BackupMethod' -Status "Iteration $n of $Iterations" -PercentComplete (100 * ($n - 1) / $Iterations)
    $db       = Join-Path -Path $folder -ChildPath "source-$n.db"
    $stopFile = Join-Path -Path $folder -ChildPath "stop-$n"
    Invoke-SqliteQuery -DataSource $db -Query 'CREATE TABLE Item (Id TEXT PRIMARY KEY, Payload TEXT NOT NULL, Number INTEGER NOT NULL)'
    $seed = New-SQLiteConnection -DataSource $db
    try {
        $null = Invoke-SqliteQuery -SQLiteConnection $seed -Query 'BEGIN'
        for ($i = 0; $i -lt 2000; $i++) {
            Invoke-SqliteQuery -SQLiteConnection $seed -Query 'INSERT INTO Item (Id, Payload, Number) VALUES (@Id, @Payload, @Number)' -SqlParameters @{
                Id = [guid]::NewGuid().ToString(); Payload = 'x' * 800; Number = $i
            }
        }
        $null = Invoke-SqliteQuery -SQLiteConnection $seed -Query 'COMMIT'
    }
    finally {
        $seed.Close(); $seed.Dispose()
    }

    $arguments = @('-NoProfile', '-NonInteractive', '-File', "`"$PSCommandPath`"", '-Role', 'Writer',
                   '-Path', "`"$db`"", '-StopFile', "`"$stopFile`"", '-PSSQLitePath', "`"$PSSQLitePath`"")
    $writer = Start-Process -FilePath $exe -ArgumentList $arguments -PassThru -WindowStyle Hidden
    Start-Sleep -Seconds $WriteSeconds

    $copies = [ordered]@{}

    # CopyItem
    $target = Join-Path -Path $folder -ChildPath "copy-$n-copyitem.db"
    $clock  = [Diagnostics.Stopwatch]::StartNew()
    $copyError = $null
    try { Copy-Item -Path $db -Destination $target -Force } catch { $copyError = $_.Exception.Message }
    $copies['CopyItem'] = @{ DurationMs = [math]::Round($clock.Elapsed.TotalMilliseconds); Error = $copyError; Path = $target }

    # VacuumInto
    $target = Join-Path -Path $folder -ChildPath "copy-$n-vacuuminto.db"
    if ($hasVacuumInto) {
        $clock = [Diagnostics.Stopwatch]::StartNew()
        $copyError = $null
        $connection = New-SQLiteConnection -DataSource $db
        try {
            $null = Invoke-SqliteQuery -SQLiteConnection $connection -Query 'PRAGMA busy_timeout = 10000;' -ErrorAction Stop
            $null = Invoke-SqliteQuery -SQLiteConnection $connection -Query 'VACUUM INTO @Target' -SqlParameters @{ Target = $target } -ErrorAction Stop 2>$null
        }
        catch { $copyError = $_.Exception.Message }
        finally { $connection.Close(); $connection.Dispose() }
        $copies['VacuumInto'] = @{ DurationMs = [math]::Round($clock.Elapsed.TotalMilliseconds); Error = $copyError; Path = $target }
    }
    else {
        $copies['VacuumInto'] = @{ DurationMs = $null; Error = "not supported: SQLite $sqliteVersion is older than 3.27"; Path = $null }
    }

    # BackupApi
    $target = Join-Path -Path $folder -ChildPath "copy-$n-backupapi.db"
    $clock  = [Diagnostics.Stopwatch]::StartNew()
    $copyError = $null
    $source = New-SQLiteConnection -DataSource $db
    $destination = New-SQLiteConnection -DataSource $target
    try {
        $source.BackupDatabase($destination, 'main', 'main', -1, $null, 0)
    }
    catch { $copyError = $_.Exception.Message }
    finally {
        $source.Close(); $source.Dispose(); $destination.Close(); $destination.Dispose()
    }
    $copies['BackupApi'] = @{ DurationMs = [math]::Round($clock.Elapsed.TotalMilliseconds); Error = $copyError; Path = $target }

    # Stop the writer, then check every copy.
    $null = New-Item -Path $stopFile -ItemType File -Force
    $writer | Wait-Process -Timeout 60 -ErrorAction SilentlyContinue
    if (-not $writer.HasExited) { $writer | Stop-Process -Force }

    $row = [ordered]@{ Iteration = $n }
    foreach ($method in $copies.Keys) {
        $copy = $copies[$method]
        if ($null -eq $copy.Path) {
            $row[$method] = [ordered]@{ Supported = $false; Ok = $null; Unreadable = $null; Integrity = $null; Rows = $null; DurationMs = $null; Error = $copy.Error }
            continue
        }
        # A copy that could not even be made counts as broken and unreadable.
        $check = @{ Integrity = $null; Rows = $null; Ok = $false; Unreadable = $true }
        if ($null -eq $copy.Error) { $check = Test-Copy -CopyPath $copy.Path }
        $row[$method] = [ordered]@{
            Supported  = $true
            Ok         = [bool]$check.Ok
            Unreadable = [bool]$check.Unreadable
            Integrity  = $check.Integrity
            Rows       = $check.Rows
            DurationMs = $copy.DurationMs
            Error      = $copy.Error
        }
    }
    $iterationsData.Add($row)
    Remove-Item -Path (Join-Path -Path $folder -ChildPath "*-$n*") -Force -ErrorAction SilentlyContinue
}
Write-Progress -Activity 'Compare-BackupMethod' -Completed

# Summary per method.
$summary = foreach ($method in 'CopyItem', 'VacuumInto', 'BackupApi') {
    $entries = @($iterationsData | ForEach-Object { $_[$method] } | Where-Object { $_.Supported })
    [ordered]@{
        Method        = $method
        Supported     = ($entries.Count -gt 0)
        Iterations    = $entries.Count
        CopiesOk      = @($entries | Where-Object { $_.Ok }).Count
        CopiesBroken  = @($entries | Where-Object { -not $_.Ok }).Count
        # The two kinds of broken copies.
        CopiesUnreadable      = @($entries | Where-Object { (-not $_.Ok) -and $_.Unreadable }).Count
        CopiesFailedIntegrity = @($entries | Where-Object { (-not $_.Ok) -and (-not $_.Unreadable) }).Count
        AvgDurationMs = $(if ($entries.Count -gt 0) { [math]::Round((($entries | Where-Object { $null -ne $_.DurationMs } | ForEach-Object { $_.DurationMs }) | Measure-Object -Average).Average) } else { $null })
    }
}

$data = [ordered]@{
    Experiment    = 'Compare-BackupMethod'
    Environment   = Get-ExperimentEnvironment
    SqliteVersion = $sqliteVersion
    Parameters    = [ordered]@{ Iterations = $Iterations; WriteSeconds = $WriteSeconds }
    Summary       = @($summary)
    Iterations    = $iterationsData.ToArray()
}
$file = Save-ExperimentResult -Name 'Compare-BackupMethod' -Data $data
Remove-Item -Path $folder -Recurse -Force -ErrorAction SilentlyContinue

$summary | ForEach-Object { [PSCustomObject]$_ } | Format-Table -AutoSize
"SQLite $sqliteVersion. Results: $file"
