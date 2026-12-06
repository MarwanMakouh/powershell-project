#Requires -Version 5.1
<#
.SYNOPSIS
    Runs the PSBar Pester tests.

.DESCRIPTION
    Runs every *.Tests.ps1 file under Tests with Pester 6, except the tests
    tagged 'Lab' (those need the lab VMs). Writes the results as NUnitXml and
    exits with code 1 when a test fails, so CI marks the run as failed.

    Windows PowerShell 5.1 ships with Pester 3.4; this script loads the
    newest installed Pester 6 explicitly.

.PARAMETER OutputPath
    File for the NUnitXml results. Default: Tests\testResults.xml.

.PARAMETER ExcludeTag
    Tags to skip. Default: Lab.

.PARAMETER CodeCoverage
    Also measure the code coverage of the module (PSBar.psm1, Public and
    Private; not the shipped PSSQLite in vendor). Writes the coverage as
    JaCoCo XML to -CoveragePath and shows the percentage at the end. In GitHub
    Actions the percentage also goes to the job summary.

.PARAMETER CoveragePath
    File for the coverage report. Default: Tests\coverage.xml.

.EXAMPLE
    .\Tests\Invoke-PSBarTests.ps1

    Runs all tests except the Lab tests.

.EXAMPLE
    .\Tests\Invoke-PSBarTests.ps1 -ExcludeTag @()

    Also runs the Lab tests.

.EXAMPLE
    .\Tests\Invoke-PSBarTests.ps1 -CodeCoverage

    Runs the tests and shows which percentage of the module code they run.
#>
[CmdletBinding()]
param (
    [ValidateNotNullOrEmpty()]
    [string]$OutputPath = (Join-Path -Path $PSScriptRoot -ChildPath 'testResults.xml'),

    [AllowEmptyCollection()]
    [string[]]$ExcludeTag = @('Lab'),

    [switch]$CodeCoverage,

    [ValidateNotNullOrEmpty()]
    [string]$CoveragePath = (Join-Path -Path $PSScriptRoot -ChildPath 'coverage.xml')
)

$ErrorActionPreference = 'Stop'

# Make sure Pester 6 is used, not the Pester 3.4 that ships with Windows.
Get-Module -Name Pester | Where-Object { $_.Version.Major -lt 6 } | Remove-Module -Force
$pester = Get-Module -ListAvailable -Name Pester |
    Where-Object { $_.Version.Major -ge 6 } |
    Sort-Object -Property Version -Descending |
    Select-Object -First 1
if ($null -eq $pester) {
    throw 'Pester 6 is required. Install it with: Install-Module -Name Pester -MinimumVersion 6.0.0 -Force -SkipPublisherCheck'
}
Import-Module -Name $pester.Path -Force

$configuration = New-PesterConfiguration
$configuration.Run.Path                = $PSScriptRoot
$configuration.Run.PassThru            = $true
$configuration.Filter.ExcludeTag       = $ExcludeTag
$configuration.TestResult.Enabled      = $true
$configuration.TestResult.OutputFormat = 'NUnitXml'
$configuration.TestResult.OutputPath   = $OutputPath
$configuration.Output.Verbosity        = 'Detailed'

if ($CodeCoverage) {
    # Only our own module code: PSBar\vendor holds PSSQLite, which is not ours.
    $moduleRoot = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'PSBar'
    $configuration.CodeCoverage.Enabled      = $true
    $configuration.CodeCoverage.Path         = @(
        (Join-Path -Path $moduleRoot -ChildPath 'PSBar.psm1'),
        (Join-Path -Path $moduleRoot -ChildPath 'Public'),
        (Join-Path -Path $moduleRoot -ChildPath 'Private')
    )
    $configuration.CodeCoverage.OutputFormat = 'JaCoCo'
    $configuration.CodeCoverage.OutputPath   = $CoveragePath
}

$result = Invoke-Pester -Configuration $configuration

if ($CodeCoverage -and ($null -ne $result.CodeCoverage)) {
    $coverage = $result.CodeCoverage
    $percent  = [math]::Round([double]$coverage.CoveragePercent, 2)
    $line     = 'Code coverage: {0} % ({1} of {2} commands, PowerShell {3})' -f $percent.ToString([Globalization.CultureInfo]::InvariantCulture),
                $coverage.CommandsExecutedCount, $coverage.CommandsAnalyzedCount, $PSVersionTable.PSVersion
    Write-Output $line
    if ($env:GITHUB_STEP_SUMMARY) {
        Add-Content -Path $env:GITHUB_STEP_SUMMARY -Value "### $line" -Encoding UTF8
    }
}

# Result is 'Failed' for failed tests and also for files that could not run.
if ($result.Result -ne 'Passed') {
    Write-Warning "Tests failed: $($result.FailedCount) failed test(s), $($result.FailedContainersCount) failed file(s)."
    exit 1
}
exit 0
