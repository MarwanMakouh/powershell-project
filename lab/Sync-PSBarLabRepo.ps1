#Requires -Version 5.1
<#
.SYNOPSIS
    Copies the PSBar code from the Hyper-V host to a lab VM, to test it there.

.DESCRIPTION
    Runs on the Hyper-V host, as administrator. Copies the folders PSBar,
    Config, Tests and lab of this repository to the VM with PowerShell Direct
    (New-PSSession -VMName and Copy-Item -ToSession), so no network share or
    domain trust is needed.

    Not copied:
      - .git (it is not inside these folders anyway)
      - SQLite databases (*.db, *.sqlite, *.db-journal)
      - logs (*.log and the folder lab\logs)
      - the real configuration Config\PSBar.config.psd1 and its .bak/.tmp:
        the VM keeps its own configuration
      - test results and exported credentials (testResults*.xml,
        coverage.xml, *.cred.xml)

    The folders PSBar, Tests and lab on the VM are emptied first, so a file
    that was deleted or renamed on the host does not stay behind on the VM
    (the module loader would still load an old function file). Config is
    never emptied, because the real configuration of the VM can live there.

    The connection uses the same retries on PSSessionStateBroken as
    Invoke-PSBarLabSetup.ps1 (Connect-LabVM in PSBarLab.Common.ps1).

    At the end it shows how many files were copied.

.PARAMETER VMName
    The VM to copy to. Default: PSBAR-CENTRAL.

.PARAMETER Credential
    An administrator account on the VM, for example BAR\Administrator or
    PSBAR-CENTRAL\Administrator.

.PARAMETER Destination
    Folder on the VM. Default: C:\PSBar.

.EXAMPLE
    $admin = Get-Credential -UserName 'BAR\Administrator' -Message 'Administrator on PSBAR-CENTRAL'
    .\lab\Sync-PSBarLabRepo.ps1 -Credential $admin

    Copies the code to C:\PSBar on PSBAR-CENTRAL.

.EXAMPLE
    .\lab\Sync-PSBarLabRepo.ps1 -Credential $admin -WhatIf

    Shows what would be copied, without changing anything on the VM.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
[OutputType([pscustomobject])]
param (
    [ValidateNotNullOrEmpty()]
    [string]$VMName = 'PSBAR-CENTRAL',

    [Parameter(Mandatory = $true)]
    [ValidateNotNull()]
    [pscredential]$Credential,

    [ValidatePattern('^[A-Za-z]:\\')]
    [string]$Destination = 'C:\PSBar'
)

# Show progress messages by default, unless the caller chose otherwise.
if (-not $PSBoundParameters.ContainsKey('InformationAction')) {
    $InformationPreference = 'Continue'
}

$repoRoot      = Split-Path -Path $PSScriptRoot -Parent
$folders       = @('PSBar', 'Config', 'Tests', 'lab')
$foldersToEmpty = @('PSBar', 'Tests', 'lab')   # never Config: the VM's real configuration can be there
$excludedNames = @('*.db', '*.sqlite', '*.db-journal', '*.log', '*.cred.xml', 'testResults*.xml', 'coverage.xml',
                   'PSBar.config.psd1', 'PSBar.config.psd1.bak', 'PSBar.config.psd1.tmp')
$excludedFolders = @('.git', 'lab\logs')

# --- Checks on the host ------------------------------------------------------------
$identity  = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object -TypeName Security.Principal.WindowsPrincipal -ArgumentList $identity
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'This script must be run as administrator on the Hyper-V host. Start PowerShell with "Run as administrator".'
}

$commonScript = Join-Path -Path $PSScriptRoot -ChildPath 'PSBarLab.Common.ps1'
if (-not (Test-Path -Path $commonScript -PathType Leaf)) {
    throw "Missing $commonScript. Keep all files of the lab folder together."
}
. $commonScript

foreach ($folder in $folders) {
    if (-not (Test-Path -Path (Join-Path -Path $repoRoot -ChildPath $folder) -PathType Container)) {
        throw "Folder '$folder' not found in $repoRoot. Run this script from a complete copy of the repository."
    }
}

# --- Which files ---------------------------------------------------------------------
# Relative paths, for example 'PSBar\Public\Admin\Get-PSBarConfig.ps1'.
$files = foreach ($folder in $folders) {
    Get-ChildItem -Path (Join-Path -Path $repoRoot -ChildPath $folder) -File -Recurse -Force -ErrorAction Stop | ForEach-Object {
        $relative = $_.FullName.Substring($repoRoot.Length).TrimStart('\', '/')
        $inExcludedFolder = $false
        foreach ($excludedFolder in $excludedFolders) {
            if (($relative -like "$excludedFolder\*") -or ($relative -like "*\$excludedFolder\*")) {
                $inExcludedFolder = $true
            }
        }
        $excludedName = $false
        foreach ($pattern in $excludedNames) {
            if ($_.Name -like $pattern) { $excludedName = $true }
        }
        if (-not ($inExcludedFolder -or $excludedName)) {
            [PSCustomObject]@{ FullName = $_.FullName; Relative = $relative; Directory = (Split-Path -Path $relative -Parent) }
        }
    }
}
$files = @($files)
Write-Information "Found $($files.Count) file(s) to copy from $repoRoot to ${VMName}:$Destination."

if (-not $PSCmdlet.ShouldProcess("${VMName}:$Destination", "Replace $($foldersToEmpty -join ', ') and copy $($files.Count) file(s)")) {
    return
}

# --- Connect (with the retries on PSSessionStateBroken) --------------------------------
$connection = Connect-LabVM -VMName $VMName -Credential $Credential
if ($connection.Outcome -eq 'InvalidCredential') {
    throw "The account $($Credential.UserName) is not accepted by $VMName. Check the user name and password."
}
if ($connection.Outcome -ne 'Connected') {
    throw "Could not connect to $VMName with PowerShell Direct: $($connection.Message)"
}
$session = $connection.Session

try {
    # --- Prepare the folders on the VM -------------------------------------------------
    $directories = @($files | ForEach-Object { $_.Directory } | Sort-Object -Unique)
    Invoke-Command -Session $session -ErrorAction Stop -ArgumentList $Destination, $foldersToEmpty, $directories -ScriptBlock {
        param ($root, $toEmpty, $relativeDirectories)
        foreach ($folder in $toEmpty) {
            $path = Join-Path -Path $root -ChildPath $folder
            if (Test-Path -Path $path) {
                Remove-Item -Path $path -Recurse -Force -ErrorAction Stop
            }
        }
        foreach ($relative in $relativeDirectories) {
            $null = New-Item -Path (Join-Path -Path $root -ChildPath $relative) -ItemType Directory -Force -ErrorAction Stop
        }
    }

    # --- Copy, one call per folder -------------------------------------------------------
    $copied = 0
    foreach ($group in ($files | Group-Object -Property Directory)) {
        $target = Join-Path -Path $Destination -ChildPath $group.Name
        $sources = @($group.Group | ForEach-Object { $_.FullName })
        Copy-Item -ToSession $session -Path $sources -Destination $target -Force -ErrorAction Stop
        $copied += $sources.Count
        Write-Verbose "Copied $($sources.Count) file(s) to $target."
    }
}
catch {
    throw "Copying to ${VMName}:$Destination failed: $($_.Exception.Message)"
}
finally {
    Remove-PSSession -Session $session
}

Write-Information "Copied $copied file(s) to ${VMName}:$Destination."
[PSCustomObject]@{
    VMName      = $VMName
    Destination = $Destination
    Folders     = ($folders -join ', ')
    FilesCopied = $copied
}
