#Requires -Version 5.1
<#
.SYNOPSIS
    Runs the PSBar Pester tests.

.DESCRIPTION
    Runs every *.Tests.ps1 file under Tests with Pester 5, except the tests
    tagged 'Lab' (those need the lab VMs). Writes the results as NUnitXml and
    exits with code 1 when a test fails, so CI marks the run as failed.

    Windows PowerShell 5.1 ships with Pester 3.4; this script loads the
    newest installed Pester 5 explicitly.

.PARAMETER OutputPath
    File for the NUnitXml results. Default: Tests\testResults.xml.

.PARAMETER ExcludeTag
    Tags to skip. Default: Lab.

.EXAMPLE
    .\Tests\Invoke-PSBarTests.ps1

    Runs all tests except the Lab tests.

.EXAMPLE
    .\Tests\Invoke-PSBarTests.ps1 -ExcludeTag @()

    Also runs the Lab tests.
#>
[CmdletBinding()]
param (
    [ValidateNotNullOrEmpty()]
    [string]$OutputPath = (Join-Path -Path $PSScriptRoot -ChildPath 'testResults.xml'),

    [AllowEmptyCollection()]
    [string[]]$ExcludeTag = @('Lab')
)

$ErrorActionPreference = 'Stop'

# Make sure Pester 5 is used, not the Pester 3.4 that ships with Windows.
Get-Module -Name Pester | Where-Object { $_.Version.Major -lt 5 } | Remove-Module -Force
$pester = Get-Module -ListAvailable -Name Pester |
    Where-Object { $_.Version.Major -ge 5 } |
    Sort-Object -Property Version -Descending |
    Select-Object -First 1
if ($null -eq $pester) {
    throw 'Pester 5 is required. Install it with: Install-Module -Name Pester -MinimumVersion 5.0.0 -Force -SkipPublisherCheck'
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

$result = Invoke-Pester -Configuration $configuration

# Result is 'Failed' for failed tests and also for files that could not run.
if ($result.Result -ne 'Passed') {
    Write-Warning "Tests failed: $($result.FailedCount) failed test(s), $($result.FailedContainersCount) failed file(s)."
    exit 1
}
exit 0
