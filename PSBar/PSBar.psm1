#Requires -Version 5.1
<#
    PSBar module loader.

    Dot-sources every .ps1 file under Private and Public (recursively) and
    exports the public functions. Each file in Public contains exactly one
    function with the same name as the file, for example
    Public\Sync\Sync-PSBarDatabase.ps1 contains Sync-PSBarDatabase.

    Note: a function is only available to the user when it is exported here
    AND listed in FunctionsToExport in PSBar.psd1.
#>

# Folder of the module, for files that ship with it (Data, vendor).
$script:PSBarModuleRoot = $PSScriptRoot

# Configuration cache, filled by Get-PSBarConfig.
$script:PSBarConfig = $null

# Whether PSSQLite is loaded, set by Test-PSBarDependency below.
$script:PSBarSqliteAvailable = $false

# The pool of background runspaces of the dashboard, opened by
# Open-PSBarUiRunspacePool while the window is built, closed when it closes.
$script:PSBarUiRunspacePool = $null

function Get-PSBarSourceFile {
    <#
    .SYNOPSIS
        Returns the .ps1 source files in a module subfolder, recursively.

    .PARAMETER Folder
        Name of the subfolder in the module, for example 'Public'.

    .EXAMPLE
        Get-PSBarSourceFile -Folder 'Private'
    #>
    [CmdletBinding()]
    [OutputType([System.IO.FileInfo])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateSet('Private', 'Public')]
        [string]$Folder
    )

    $path = Join-Path -Path $PSScriptRoot -ChildPath $Folder
    if (-not (Test-Path -Path $path -PathType Container)) {
        Write-Verbose "Folder '$path' does not exist, nothing to load."
        return
    }

    Get-ChildItem -Path $path -Filter '*.ps1' -File -Recurse -ErrorAction Stop |
        Where-Object { $_.Name -notlike '*.Tests.ps1' } |
        Sort-Object -Property FullName
}

# Private first, so public functions can rely on the helpers being defined.
$privateFiles = @(Get-PSBarSourceFile -Folder 'Private')
$publicFiles  = @(Get-PSBarSourceFile -Folder 'Public')

foreach ($file in @($privateFiles + $publicFiles)) {
    try {
        Write-Verbose "Loading $($file.FullName)"
        . $file.FullName
    }
    catch {
        throw "PSBar: failed to load '$($file.FullName)': $($_.Exception.Message)"
    }
}

# Dependencies are checked after loading, so a missing PSSQLite gives a
# warning instead of stopping the import.
$null = Test-PSBarDependency

# One function per file: the file name is the function name.
$publicFunctions = @($publicFiles | ForEach-Object { $_.BaseName })
Export-ModuleMember -Function $publicFunctions
