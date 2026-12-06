#Requires -Version 5.1
<#
.SYNOPSIS
    Compares PSSQLite with Microsoft.Data.Sqlite: speed of 5000 parameterized
    inserts, whether each works in this PowerShell edition, and how many
    installation steps each needs.

.DESCRIPTION
    Run it once in Windows PowerShell 5.1 and once in PowerShell 7; every run
    writes its own JSON file to experiments\results.

    Measured, each in a new database file and inside one transaction:

      PSSQLite / Invoke-SqliteQuery   one Invoke-SqliteQuery call per row with
                                      -SqlParameters, on one open connection
                                      (the way PSBar writes)
      PSSQLite / ADO.NET              the System.Data.SQLite provider that
                                      PSSQLite loads, used directly: one
                                      prepared command, 5000 executions
      Microsoft.Data.Sqlite / ADO.NET the same with Microsoft.Data.Sqlite

    The difference between the first two is the cost of the cmdlet; the
    difference between the last two is the provider itself.

    PSSQLite is taken from PSBar\vendor in this repository, or from the
    installed modules. Microsoft.Data.Sqlite is not part of Windows
    PowerShell or PowerShell 7: -Install downloads the NuGet packages it needs
    from nuget.org into experiments\lib and records every step. Without
    -Install, the script uses experiments\lib when it exists, and otherwise
    records Microsoft.Data.Sqlite as not installed.

    Every result row has Works ($true/$false), the error when it failed, the
    SQLite version, the duration, the number of rows in the database
    afterwards and the installation steps.

.PARAMETER RowCount
    Number of inserts per variant. Default: 5000.

.PARAMETER Install
    Download Microsoft.Data.Sqlite and its dependencies from nuget.org into
    experiments\lib (needs internet access to api.nuget.org).

.PARAMETER PSSQLitePath
    Path of PSSQLite.psd1. Default: PSBar\vendor\PSSQLite\1.1.0 in this
    repository, otherwise the installed module.

.EXAMPLE
    .\experiments\Compare-SqliteProvider.ps1 -Install

    Downloads Microsoft.Data.Sqlite once, then measures both providers.

.EXAMPLE
    pwsh -NoProfile -File .\experiments\Compare-SqliteProvider.ps1

    The same measurement in PowerShell 7, with the downloaded packages.
#>
[CmdletBinding()]
param (
    [ValidateRange(1, 1000000)]
    [int]$RowCount = 5000,

    [switch]$Install,

    [ValidateNotNullOrEmpty()]
    [string]$PSSQLitePath = (Join-Path -Path $PSScriptRoot -ChildPath '..\PSBar\vendor\PSSQLite\1.1.0\PSSQLite.psd1')
)

$ErrorActionPreference = 'Stop'

# --- Helpers ------------------------------------------------------------------------------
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

function New-ResultRow {
    [CmdletBinding()]
    param ([string]$Provider, [string]$Variant, [string[]]$InstallSteps)
    [ordered]@{
        Provider         = $Provider
        Variant          = $Variant
        Works            = $false
        Error            = $null
        SqliteVersion    = $null
        DurationMs       = $null
        InsertsPerSecond = $null
        RowsInDatabase   = $null
        InstallSteps     = $InstallSteps
        InstallStepCount = @($InstallSteps).Count
    }
}

$workFolder = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath ('psbar-exp-' + [guid]::NewGuid().ToString('N'))
$null = New-Item -Path $workFolder -ItemType Directory -Force
$createSql = 'CREATE TABLE Item (Id TEXT PRIMARY KEY, Name TEXT NOT NULL, Quantity INTEGER NOT NULL, CreatedUtc TEXT NOT NULL)'
$insertSql = 'INSERT INTO Item (Id, Name, Quantity, CreatedUtc) VALUES (@Id, @Name, @Quantity, @CreatedUtc)'
$results   = New-Object -TypeName 'System.Collections.Generic.List[object]'

# --- PSSQLite -----------------------------------------------------------------------------
$pssqliteSteps = @(
    'Install-Module -Name PSSQLite (or ship the module folder, as PSBar does in PSBar\vendor)',
    'Import-Module PSSQLite'
)
$cmdletRow = New-ResultRow -Provider 'PSSQLite 1.1.0' -Variant 'Invoke-SqliteQuery per row' -InstallSteps $pssqliteSteps
$adoRow    = New-ResultRow -Provider 'PSSQLite 1.1.0 (System.Data.SQLite)' -Variant 'ADO.NET prepared command' -InstallSteps $pssqliteSteps
try {
    if (Test-Path -Path $PSSQLitePath) {
        Import-Module -Name (Resolve-Path -Path $PSSQLitePath).Path -Force
    }
    else {
        Import-Module -Name PSSQLite
    }

    # Variant 1: Invoke-SqliteQuery per row.
    $db = Join-Path -Path $workFolder -ChildPath 'pssqlite-cmdlet.db'
    $connection = New-SQLiteConnection -DataSource $db
    try {
        Invoke-SqliteQuery -SQLiteConnection $connection -Query $createSql
        $cmdletRow.SqliteVersion = [string](Invoke-SqliteQuery -SQLiteConnection $connection -Query 'SELECT sqlite_version() AS V').V
        $clock = [Diagnostics.Stopwatch]::StartNew()
        Invoke-SqliteQuery -SQLiteConnection $connection -Query 'BEGIN'
        for ($i = 0; $i -lt $RowCount; $i++) {
            Invoke-SqliteQuery -SQLiteConnection $connection -Query $insertSql -SqlParameters @{
                Id = [guid]::NewGuid().ToString(); Name = "Item $i"; Quantity = $i; CreatedUtc = [DateTime]::UtcNow.ToString('o')
            }
        }
        Invoke-SqliteQuery -SQLiteConnection $connection -Query 'COMMIT'
        $clock.Stop()
        $cmdletRow.DurationMs     = [math]::Round($clock.Elapsed.TotalMilliseconds)
        $cmdletRow.RowsInDatabase = [int](Invoke-SqliteQuery -SQLiteConnection $connection -Query 'SELECT COUNT(*) AS N FROM Item').N
        $cmdletRow.Works          = ($cmdletRow.RowsInDatabase -eq $RowCount)
    }
    finally {
        $connection.Close(); $connection.Dispose()
    }

    # Variant 2: the provider of PSSQLite, without the cmdlet.
    $db = Join-Path -Path $workFolder -ChildPath 'pssqlite-ado.db'
    $connection = New-SQLiteConnection -DataSource $db
    try {
        $command = $connection.CreateCommand()
        $command.CommandText = $createSql
        $null = $command.ExecuteNonQuery()
        $command.CommandText = 'SELECT sqlite_version()'
        $adoRow.SqliteVersion = [string]$command.ExecuteScalar()

        $clock = [Diagnostics.Stopwatch]::StartNew()
        $transaction = $connection.BeginTransaction()
        $insert = $connection.CreateCommand()
        $insert.Transaction = $transaction
        $insert.CommandText = $insertSql
        foreach ($name in '@Id', '@Name', '@Quantity', '@CreatedUtc') {
            $parameter = $insert.CreateParameter(); $parameter.ParameterName = $name; $null = $insert.Parameters.Add($parameter)
        }
        $insert.Prepare()
        for ($i = 0; $i -lt $RowCount; $i++) {
            $insert.Parameters['@Id'].Value         = [guid]::NewGuid().ToString()
            $insert.Parameters['@Name'].Value       = "Item $i"
            $insert.Parameters['@Quantity'].Value   = $i
            $insert.Parameters['@CreatedUtc'].Value = [DateTime]::UtcNow.ToString('o')
            $null = $insert.ExecuteNonQuery()
        }
        $transaction.Commit()
        $clock.Stop()
        $adoRow.DurationMs = [math]::Round($clock.Elapsed.TotalMilliseconds)
        $command.CommandText = 'SELECT COUNT(*) FROM Item'
        $adoRow.RowsInDatabase = [int]$command.ExecuteScalar()
        $adoRow.Works = ($adoRow.RowsInDatabase -eq $RowCount)
    }
    finally {
        $connection.Close(); $connection.Dispose()
    }
}
catch {
    $message = $_.Exception.Message
    if (-not $cmdletRow.Works -and -not $cmdletRow.Error) { $cmdletRow.Error = $message }
    if (-not $adoRow.Works) { $adoRow.Error = $message }
}
$results.Add($cmdletRow)
$results.Add($adoRow)

# --- Microsoft.Data.Sqlite ----------------------------------------------------------------
# The packages, in the order they are needed. Versions that belong together:
# Microsoft.Data.Sqlite.Core 8.0.0 needs SQLitePCLRaw.core 2.1.6 or newer.
$packages = @(
    @{ Id = 'Microsoft.Data.Sqlite.Core';        Version = '8.0.0' }
    @{ Id = 'SQLitePCLRaw.core';                 Version = '2.1.6' }
    @{ Id = 'SQLitePCLRaw.provider.e_sqlite3';   Version = '2.1.6' }
    @{ Id = 'SQLitePCLRaw.bundle_e_sqlite3';     Version = '2.1.6' }
    @{ Id = 'SQLitePCLRaw.lib.e_sqlite3';        Version = '2.1.6' }
)
# .NET Framework (Windows PowerShell 5.1) has no System.Memory and friends;
# the netstandard2.0 builds above need them.
if ($PSVersionTable.PSEdition -eq 'Desktop') {
    $packages += @(
        @{ Id = 'System.Memory';                              Version = '4.5.5' }
        @{ Id = 'System.Buffers';                             Version = '4.5.1' }
        @{ Id = 'System.Runtime.CompilerServices.Unsafe';     Version = '4.5.3' }
        @{ Id = 'System.Numerics.Vectors';                    Version = '4.5.0' }
    )
}
$architecture = 'win-x86'
if ([Environment]::Is64BitProcess) { $architecture = 'win-x64' }
$libFolder = Join-Path -Path $PSScriptRoot -ChildPath ('lib\{0}' -f $PSVersionTable.PSEdition)

$mdsSteps = New-Object -TypeName 'System.Collections.Generic.List[string]'
foreach ($package in $packages) {
    $mdsSteps.Add(('Download NuGet package {0} {1} and extract its DLL (netstandard2.0)' -f $package.Id, $package.Version))
}
$mdsSteps.Add("Copy the native e_sqlite3.dll ($architecture) next to the DLLs and add that folder to PATH")
if ($PSVersionTable.PSEdition -eq 'Desktop') {
    $mdsSteps.Add('Register an AssemblyResolve handler: .NET Framework has no binding redirects for powershell.exe')
}
$mdsSteps.Add('Add-Type -Path for every managed DLL, in dependency order')
$mdsSteps.Add('[SQLitePCL.Batteries_V2]::Init()')
$mdsRow = New-ResultRow -Provider 'Microsoft.Data.Sqlite 8.0.0' -Variant 'ADO.NET prepared command' -InstallSteps $mdsSteps.ToArray()

try {
    if ($Install) {
        $null = New-Item -Path $libFolder -ItemType Directory -Force
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        foreach ($package in $packages) {
            $id      = $package.Id.ToLowerInvariant()
            $version = $package.Version
            $url     = "https://api.nuget.org/v3-flatcontainer/$id/$version/$id.$version.nupkg"
            $zip     = Join-Path -Path $workFolder -ChildPath "$id.$version.zip"
            $target  = Join-Path -Path $workFolder -ChildPath "$id.$version"
            Write-Verbose "Downloading $url"
            Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing
            Expand-Archive -Path $zip -DestinationPath $target -Force
            # The first lib folder that this .NET can load: netstandard2.0
            # works on both; the others are fallbacks for a package without it.
            $frameworks = @('netstandard2.0', 'net6.0', 'net461', 'net462')
            if ($PSVersionTable.PSEdition -eq 'Desktop') { $frameworks = @('netstandard2.0', 'net461', 'net462') }
            foreach ($framework in $frameworks) {
                $managed = Join-Path -Path $target -ChildPath "lib\$framework"
                if (Test-Path -Path $managed) {
                    Get-ChildItem -Path $managed -Filter '*.dll' | Copy-Item -Destination $libFolder -Force
                    Write-Verbose "$($package.Id): lib\$framework"
                    break
                }
            }
            $native = Join-Path -Path $target -ChildPath "runtimes\$architecture\native\e_sqlite3.dll"
            if (Test-Path -Path $native) { Copy-Item -Path $native -Destination $libFolder -Force }
        }
    }

    if (-not (Test-Path -Path (Join-Path -Path $libFolder -ChildPath 'Microsoft.Data.Sqlite.dll'))) {
        throw "Microsoft.Data.Sqlite is not installed in $libFolder. Run this script with -Install."
    }

    $env:PATH = $libFolder + [IO.Path]::PathSeparator + $env:PATH
    if ($PSVersionTable.PSEdition -eq 'Desktop') {
        # Load a requested assembly from the lib folder by its simple name,
        # whatever version is asked for.
        $resolver = [ResolveEventHandler] {
            param ($sender, $eventArgs)
            $simpleName = (New-Object -TypeName Reflection.AssemblyName -ArgumentList $eventArgs.Name).Name
            $candidate  = Join-Path -Path $libFolder -ChildPath "$simpleName.dll"
            if (Test-Path -Path $candidate) { return [Reflection.Assembly]::LoadFrom($candidate) }
            return $null
        }.GetNewClosure()
        [AppDomain]::CurrentDomain.add_AssemblyResolve($resolver)
    }
    $loadOrder = @('System.Runtime.CompilerServices.Unsafe', 'System.Buffers', 'System.Numerics.Vectors', 'System.Memory',
                   'SQLitePCLRaw.core', 'SQLitePCLRaw.provider.e_sqlite3', 'SQLitePCLRaw.batteries_v2', 'Microsoft.Data.Sqlite')
    foreach ($name in $loadOrder) {
        $dll = Join-Path -Path $libFolder -ChildPath "$name.dll"
        if (Test-Path -Path $dll) { Add-Type -Path $dll }
    }
    [SQLitePCL.Batteries_V2]::Init()

    $db = Join-Path -Path $workFolder -ChildPath 'microsoft-data-sqlite.db'
    $connection = New-Object -TypeName Microsoft.Data.Sqlite.SqliteConnection -ArgumentList "Data Source=$db"
    $connection.Open()
    try {
        $command = $connection.CreateCommand()
        $command.CommandText = $createSql
        $null = $command.ExecuteNonQuery()
        $command.CommandText = 'SELECT sqlite_version()'
        $mdsRow.SqliteVersion = [string]$command.ExecuteScalar()

        $clock = [Diagnostics.Stopwatch]::StartNew()
        $transaction = $connection.BeginTransaction()
        $insert = $connection.CreateCommand()
        $insert.Transaction = $transaction
        $insert.CommandText = $insertSql
        foreach ($name in '@Id', '@Name', '@Quantity', '@CreatedUtc') {
            $parameter = $insert.CreateParameter(); $parameter.ParameterName = $name; $null = $insert.Parameters.Add($parameter)
        }
        # Microsoft.Data.Sqlite needs a value for every parameter before Prepare.
        for ($i = 0; $i -lt $RowCount; $i++) {
            $insert.Parameters['@Id'].Value         = [guid]::NewGuid().ToString()
            $insert.Parameters['@Name'].Value       = "Item $i"
            $insert.Parameters['@Quantity'].Value   = $i
            $insert.Parameters['@CreatedUtc'].Value = [DateTime]::UtcNow.ToString('o')
            if ($i -eq 0) { $insert.Prepare() }
            $null = $insert.ExecuteNonQuery()
        }
        $transaction.Commit()
        $clock.Stop()
        $mdsRow.DurationMs = [math]::Round($clock.Elapsed.TotalMilliseconds)
        $command.CommandText = 'SELECT COUNT(*) FROM Item'
        $mdsRow.RowsInDatabase = [int]$command.ExecuteScalar()
        $mdsRow.Works = ($mdsRow.RowsInDatabase -eq $RowCount)
    }
    finally {
        $connection.Close(); $connection.Dispose()
    }
}
catch {
    $mdsRow.Error = $_.Exception.Message
    if ($null -ne $_.Exception.InnerException) { $mdsRow.Error += ' | ' + $_.Exception.InnerException.Message }
}
$results.Add($mdsRow)

foreach ($row in $results) {
    if ($row.Works -and $row.DurationMs -gt 0) { $row.InsertsPerSecond = [math]::Round($RowCount / ($row.DurationMs / 1000)) }
}

# --- Save ---------------------------------------------------------------------------------
$data = [ordered]@{
    Experiment  = 'Compare-SqliteProvider'
    Environment = Get-ExperimentEnvironment
    Parameters  = [ordered]@{ RowCount = $RowCount }
    Results     = $results.ToArray()
}
$file = Save-ExperimentResult -Name 'Compare-SqliteProvider' -Data $data
Remove-Item -Path $workFolder -Recurse -Force -ErrorAction SilentlyContinue

$results | ForEach-Object { [PSCustomObject]$_ } | Format-Table Provider, Variant, Works, SqliteVersion, DurationMs, InsertsPerSecond, InstallStepCount -AutoSize
"Results: $file"
