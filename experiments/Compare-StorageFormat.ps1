#Requires -Version 5.1
<#
.SYNOPSIS
    Compares SQLite with one JSON file when two processes write at the same
    time: how many records are lost, and does the file stay readable?

.DESCRIPTION
    Starts two new PowerShell processes (the same edition as this one) that
    each write -RecordCount records at the same moment, first to one JSON
    file, then to one SQLite database:

      Json    every record: read the whole file, add the record, write the
              whole file back. That is how a JSON file is updated: it has no
              way to append one record or to lock part of it. A read or a
              parse that fails is tried again up to 5 times (10 ms apart);
              after that the record counts as failed in that writer.
      Sqlite  every record: one parameterized INSERT through PSSQLite, in
              its own transaction, with PRAGMA busy_timeout = 5000 so a writer
              waits for the other instead of failing.

    Afterwards the script checks the result:
      - Json:   can the file still be parsed? How many of the expected
                records (2 x RecordCount) are in it, how many are missing?
      - Sqlite: does PRAGMA integrity_check say 'ok'? How many rows are there?

    Both writers wait for the same start time, so they really overlap.
    Run it in Windows PowerShell 5.1 and in PowerShell 7 if you want both.

.PARAMETER RecordCount
    Records per writer. Default: 500.

.PARAMETER PSSQLitePath
    Path of PSSQLite.psd1. Default: PSBar\vendor\PSSQLite\1.1.0 in this
    repository.

.PARAMETER Role
    Internal: 'Writer' when the script runs as one of the two writers.

.PARAMETER Format
    Internal (writer): Json or Sqlite.

.PARAMETER Path
    Internal (writer): the file to write to.

.PARAMETER WriterId
    Internal (writer): A or B.

.PARAMETER StartUtc
    Internal (writer): the moment to start, as ISO 8601 UTC.

.PARAMETER ReportPath
    Internal (writer): where the writer saves its own counts.

.EXAMPLE
    .\experiments\Compare-StorageFormat.ps1

    Two writers of 500 records each, to JSON and to SQLite.

.EXAMPLE
    .\experiments\Compare-StorageFormat.ps1 -RecordCount 2000

    The same with more records, so the writers overlap longer.
#>
[CmdletBinding()]
param (
    [ValidateRange(1, 100000)]
    [int]$RecordCount = 500,

    [ValidateNotNullOrEmpty()]
    [string]$PSSQLitePath = (Join-Path -Path $PSScriptRoot -ChildPath '..\PSBar\vendor\PSSQLite\1.1.0\PSSQLite.psd1'),

    [ValidateSet('Main', 'Writer')]
    [string]$Role = 'Main',

    [ValidateSet('Json', 'Sqlite')]
    [string]$Format,

    [string]$Path,

    [ValidateSet('A', 'B')]
    [string]$WriterId,

    [string]$StartUtc,

    [string]$ReportPath
)

$ErrorActionPreference = 'Stop'

# =========================================================================================
# Writer: runs in its own process.
# =========================================================================================
if ($Role -eq 'Writer') {
    $culture = [Globalization.CultureInfo]::InvariantCulture
    $start   = [DateTime]::ParseExact($StartUtc, 'o', $culture).ToUniversalTime()
    while ([DateTime]::UtcNow -lt $start) { Start-Sleep -Milliseconds 5 }

    $failed   = 0
    $retries  = 0
    $errors   = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $clock    = [Diagnostics.Stopwatch]::StartNew()

    if ($Format -eq 'Json') {
        for ($i = 0; $i -lt $RecordCount; $i++) {
            $record = [PSCustomObject]@{ Id = "$WriterId-$i"; Writer = $WriterId; Number = $i; WrittenUtc = [DateTime]::UtcNow.ToString('o') }
            $done = $false
            for ($attempt = 1; ($attempt -le 5) -and -not $done; $attempt++) {
                try {
                    $text = [IO.File]::ReadAllText($Path)
                    $list = New-Object -TypeName 'System.Collections.Generic.List[object]'
                    if (-not [string]::IsNullOrWhiteSpace($text)) {
                        # -InputObject and foreach: Windows PowerShell 5.1 sends
                        # a JSON array down the pipeline as ONE object.
                        $parsed = ConvertFrom-Json -InputObject $text
                        foreach ($item in $parsed) { if ($null -ne $item) { $list.Add($item) } }
                    }
                    $list.Add($record)
                    [IO.File]::WriteAllText($Path, (ConvertTo-Json -InputObject $list.ToArray() -Depth 3 -Compress))
                    $done = $true
                }
                catch {
                    $retries++
                    if ($errors.Count -lt 20) { $errors.Add($_.Exception.Message) }
                    Start-Sleep -Milliseconds 10
                }
            }
            if (-not $done) { $failed++ }
        }
    }
    else {
        Import-Module -Name $PSSQLitePath -Force
        $connection = New-SQLiteConnection -DataSource $Path
        try {
            $null = Invoke-SqliteQuery -SQLiteConnection $connection -Query 'PRAGMA busy_timeout = 5000;'
            for ($i = 0; $i -lt $RecordCount; $i++) {
                try {
                    Invoke-SqliteQuery -SQLiteConnection $connection -Query 'INSERT INTO Record (Id, Writer, Number, WrittenUtc) VALUES (@Id, @Writer, @Number, @WrittenUtc)' -SqlParameters @{
                        Id = "$WriterId-$i"; Writer = $WriterId; Number = $i; WrittenUtc = [DateTime]::UtcNow.ToString('o')
                    }
                }
                catch {
                    $failed++
                    if ($errors.Count -lt 20) { $errors.Add($_.Exception.Message) }
                }
            }
        }
        finally {
            $connection.Close(); $connection.Dispose()
        }
    }

    $clock.Stop()
    [ordered]@{
        WriterId   = $WriterId
        Format     = $Format
        Attempted  = $RecordCount
        Failed     = $failed
        Retries    = $retries
        DurationMs = [math]::Round($clock.Elapsed.TotalMilliseconds)
        Errors     = $errors.ToArray()
    } | ConvertTo-Json -Depth 3 | Set-Content -Path $ReportPath -Encoding UTF8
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

# Starts the two writers for one format and waits for both.
function Invoke-WriterPair {
    [CmdletBinding()]
    param ([string]$Format, [string]$Target, [string]$Folder)
    $exe     = (Get-Process -Id $PID).Path
    $startAt = [DateTime]::UtcNow.AddSeconds(3).ToString('o')
    $reports = @{}
    $processes = foreach ($id in 'A', 'B') {
        $reports[$id] = Join-Path -Path $Folder -ChildPath "writer-$Format-$id.json"
        $arguments = @('-NoProfile', '-NonInteractive', '-File', "`"$PSCommandPath`"", '-Role', 'Writer', '-Format', $Format,
                       '-Path', "`"$Target`"", '-WriterId', $id, '-StartUtc', $startAt, '-RecordCount', $RecordCount,
                       '-ReportPath', "`"$($reports[$id])`"", '-PSSQLitePath', "`"$PSSQLitePath`"")
        Start-Process -FilePath $exe -ArgumentList $arguments -PassThru -WindowStyle Hidden
    }
    $processes | Wait-Process -Timeout 900
    foreach ($id in 'A', 'B') {
        if (Test-Path -Path $reports[$id]) {
            Get-Content -Path $reports[$id] -Raw | ConvertFrom-Json
        }
        else {
            [PSCustomObject]@{ WriterId = $id; Format = $Format; Attempted = $RecordCount; Failed = $null; Errors = @('The writer wrote no report: it crashed or did not start.') }
        }
    }
}

$PSSQLitePath = (Resolve-Path -Path $PSSQLitePath).Path
Import-Module -Name $PSSQLitePath -Force
$expected = 2 * $RecordCount
$folder   = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath ('psbar-exp-' + [guid]::NewGuid().ToString('N'))
$null = New-Item -Path $folder -ItemType Directory -Force
$results = New-Object -TypeName 'System.Collections.Generic.List[object]'

# --- JSON ---------------------------------------------------------------------------------
$jsonFile = Join-Path -Path $folder -ChildPath 'records.json'
[IO.File]::WriteAllText($jsonFile, '[]')
Write-Verbose 'JSON: two writers start in 3 seconds.'
$writers = @(Invoke-WriterPair -Format Json -Target $jsonFile -Folder $folder)
$readable = $false; $found = 0; $unique = 0; $readError = $null
try {
    $parsed   = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($jsonFile))
    $records  = @($parsed | Where-Object { $null -ne $_ })
    $readable = $true
    $found    = $records.Count
    $unique   = @($records | ForEach-Object { $_.Id } | Sort-Object -Unique).Count
}
catch {
    $readError = $_.Exception.Message
}
$results.Add([ordered]@{
    Format            = 'Json'
    Expected          = $expected
    FileReadable      = $readable
    ReadError         = $readError
    RecordsFound      = $found
    UniqueRecords     = $unique
    RecordsLost       = $(if ($readable) { $expected - $unique } else { $expected })
    WriterFailures    = [int](($writers | Measure-Object -Property Failed -Sum).Sum)
    WriterRetries     = [int](($writers | Measure-Object -Property Retries -Sum).Sum)
    IntegrityCheck    = $null
    Writers           = $writers
})

# --- SQLite -------------------------------------------------------------------------------
$dbFile = Join-Path -Path $folder -ChildPath 'records.db'
Invoke-SqliteQuery -DataSource $dbFile -Query 'CREATE TABLE Record (Id TEXT PRIMARY KEY, Writer TEXT NOT NULL, Number INTEGER NOT NULL, WrittenUtc TEXT NOT NULL)'
Write-Verbose 'SQLite: two writers start in 3 seconds.'
$writers   = @(Invoke-WriterPair -Format Sqlite -Target $dbFile -Folder $folder)
$integrity = [string](Invoke-SqliteQuery -DataSource $dbFile -Query 'PRAGMA integrity_check' -As SingleValue)
$rows      = [int](Invoke-SqliteQuery -DataSource $dbFile -Query 'SELECT COUNT(*) FROM Record' -As SingleValue)
$results.Add([ordered]@{
    Format            = 'Sqlite'
    Expected          = $expected
    FileReadable      = ($integrity -eq 'ok')
    ReadError         = $null
    RecordsFound      = $rows
    UniqueRecords     = $rows
    RecordsLost       = $expected - $rows
    WriterFailures    = [int](($writers | Measure-Object -Property Failed -Sum).Sum)
    WriterRetries     = 0
    IntegrityCheck    = $integrity
    Writers           = $writers
})

$data = [ordered]@{
    Experiment  = 'Compare-StorageFormat'
    Environment = Get-ExperimentEnvironment
    Parameters  = [ordered]@{ RecordCount = $RecordCount; Writers = 2 }
    Results     = $results.ToArray()
}
$file = Save-ExperimentResult -Name 'Compare-StorageFormat' -Data $data
Remove-Item -Path $folder -Recurse -Force -ErrorAction SilentlyContinue

$results | ForEach-Object { [PSCustomObject]$_ } | Format-Table Format, Expected, FileReadable, UniqueRecords, RecordsLost, WriterFailures, IntegrityCheck -AutoSize
"Results: $file"
