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

    Only what changed is copied. The SHA256 hash of every file on the host
    is compared with the file on the VM:
      - a file that is missing on the VM or has another content is copied
      - an identical file is left alone. That matters for the native DLL of
        PSSQLite (SQLite.Interop.dll): a PowerShell session on the VM that
        imported PSBar from this folder keeps it locked, so it could not be
        replaced, but it rarely changes
      - in PSBar, Tests and lab, a file that no longer exists on the host is
        removed from the VM, with the folders that become empty. A deleted or
        renamed file must not stay behind: the module loader would still load
        an old function file. Config is never cleaned, because the real
        configuration of the VM can live there. Files that are never copied
        (databases, logs, ...) are left alone on the VM too.

    When a file that must be replaced or removed is in use, the script stops
    with the name of the file and how to free it: close the PowerShell
    sessions on the VM that imported PSBar from this folder (Exit-PSSession).

    The connection uses the same retries on PSSessionStateBroken as
    Invoke-PSBarLabSetup.ps1 (Connect-LabVM in PSBarLab.Common.ps1).

    At the end it shows how many files were copied, left alone and removed.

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
$foldersToEmpty = @('PSBar', 'Tests', 'lab')   # cleaned; never Config: the VM's real configuration can be there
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
# Relative paths, for example 'PSBar\Public\Admin\Get-PSBarConfig.ps1', with the
# SHA256 hash of the content.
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
            [PSCustomObject]@{
                FullName  = $_.FullName
                Relative  = $relative
                Directory = (Split-Path -Path $relative -Parent)
                Hash      = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash
            }
        }
    }
}
$files = @($files)
Write-Information "Found $($files.Count) file(s) in $repoRoot to synchronize with ${VMName}:$Destination."

if (-not $PSCmdlet.ShouldProcess("${VMName}:$Destination", "Synchronize $($folders -join ', ') ($($files.Count) file(s)): copy what changed, remove from $($foldersToEmpty -join ', ') what no longer exists")) {
    return
}
$manifest = @{}   # relative path -> hash; hashtable keys compare case-insensitively, like Windows paths
foreach ($file in $files) { $manifest[$file.Relative] = $file.Hash }
$lockHint = "Close the PowerShell sessions on $VMName that imported PSBar from $Destination (Exit-PSSession, or close the window) and run this script again."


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
    # --- On the VM: remove what no longer exists, find what changed ---------------------
    $plan = Invoke-Command -Session $session -ErrorAction Stop -ArgumentList $Destination, $foldersToEmpty, $manifest, $excludedNames, $excludedFolders -ScriptBlock {
        param ($root, $toClean, $manifest, $excludedNames, $excludedFolders)
        $root     = $root.TrimEnd('\')
        $removed  = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $changed  = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $problems = New-Object -TypeName 'System.Collections.Generic.List[string]'

        # Files that are never copied (databases, logs, ...) belong to the VM: leave them.
        $isExcluded = {
            param ($relative)
            $name = Split-Path -Path $relative -Leaf
            foreach ($pattern in $excludedNames) { if ($name -like $pattern) { return $true } }
            foreach ($folder in $excludedFolders) {
                if (($relative -like "$folder\*") -or ($relative -like "*\$folder\*")) { return $true }
            }
            $false
        }

        # 1. In PSBar, Tests and lab: remove the files that are gone on the host.
        foreach ($folder in $toClean) {
            $path = Join-Path -Path $root -ChildPath $folder
            if (-not (Test-Path -LiteralPath $path)) { continue }
            foreach ($item in @(Get-ChildItem -LiteralPath $path -File -Recurse -Force)) {
                $relative = $item.FullName.Substring($root.Length + 1)
                if ($manifest.ContainsKey($relative) -or (& $isExcluded $relative)) { continue }
                try {
                    Remove-Item -LiteralPath $item.FullName -Force -ErrorAction Stop
                    $removed.Add($relative)
                }
                catch {
                    $problems.Add("$relative ($($_.Exception.Message))")
                }
            }
            # Folders that became empty, the deepest first.
            foreach ($directory in @(Get-ChildItem -LiteralPath $path -Directory -Recurse -Force | Sort-Object -Property { $_.FullName.Length } -Descending)) {
                if (@(Get-ChildItem -LiteralPath $directory.FullName -Force).Count -eq 0) {
                    Remove-Item -LiteralPath $directory.FullName -Force -ErrorAction SilentlyContinue
                }
            }
        }

        # 2. The files of the host that are missing here or have another content.
        foreach ($relative in @($manifest.Keys)) {
            $path = Join-Path -Path $root -ChildPath $relative
            if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
                $changed.Add($relative)
            }
            elseif ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $manifest[$relative]) {
                $changed.Add($relative)
            }
        }
        foreach ($relative in $changed) {
            $null = New-Item -Path (Split-Path -Path (Join-Path -Path $root -ChildPath $relative) -Parent) -ItemType Directory -Force -ErrorAction Stop
        }

        New-Object -TypeName PSObject -Property @{ Removed = $removed.ToArray(); Changed = $changed.ToArray(); Problems = $problems.ToArray() }
    }

    if (@($plan.Problems).Count -gt 0) {
        throw "these file(s) are in use on $VMName and could not be removed: $(@($plan.Problems) -join '; '). $lockHint"
    }

    # --- Copy only what changed, one call per folder ---------------------------------------
    $toCopy = @($files | Where-Object { @($plan.Changed) -contains $_.Relative })
    $copied = 0
    foreach ($group in ($toCopy | Group-Object -Property Directory)) {
        $target = Join-Path -Path $Destination -ChildPath $group.Name
        $sources = @($group.Group | ForEach-Object { $_.FullName })
        try {
            Copy-Item -ToSession $session -Path $sources -Destination $target -Force -ErrorAction Stop
        }
        catch {
            throw "a file in $target could not be replaced: $($_.Exception.Message) $lockHint"
        }
        $copied += $sources.Count
        Write-Verbose "Copied $($sources.Count) file(s) to ${target}: $(($group.Group | ForEach-Object { Split-Path -Path $_.Relative -Leaf }) -join ', ')."
    }
}
catch {
    throw "Copying to ${VMName}:$Destination failed: $($_.Exception.Message)"
}
finally {
    Remove-PSSession -Session $session -WhatIf:$false
}

$removedCount = @($plan.Removed).Count
Write-Information "Copied $copied file(s), left $($files.Count - $copied) unchanged file(s) alone and removed $removedCount old file(s) on ${VMName}:$Destination."
[PSCustomObject]@{
    VMName         = $VMName
    Destination    = $Destination
    Folders        = ($folders -join ', ')
    FilesCopied    = $copied
    FilesUnchanged = $files.Count - $copied
    FilesRemoved   = $removedCount
}
