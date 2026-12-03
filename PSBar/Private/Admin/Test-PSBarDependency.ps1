function Test-PSBarDependency {
    <#
    .SYNOPSIS
        Checks whether PSSQLite is available and loads it.

    .DESCRIPTION
        Called by PSBar.psm1 when the module is imported. Looks for PSSQLite:
          1. shipped with the module in PSBar\vendor\PSSQLite\<version>
             (placed there with Save-Module -Name PSSQLite -Path PSBar\vendor)
          2. only when that copy is missing or cannot be loaded: installed on
             this machine (Get-Module -ListAvailable)

        The shipped copy comes first: every host then uses the same, tested
        version, also a host that has another version installed.

        When PSSQLite is found it is imported and $script:PSBarSqliteAvailable
        becomes $true. When it is not found the module still loads, with one
        warning that explains how to get it: Get-Help and the configuration
        cmdlets keep working, only the database functions give an error.

        ImportExcel is deliberately not checked here; only the export
        function needs it, so it is checked there.

    .EXAMPLE
        Test-PSBarDependency

        Returns $true when PSSQLite is loaded, $false (with a warning) when not.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param ()

    $script:PSBarSqliteAvailable = $false

    # --- 1. Shipped in the vendor folder ----------------------------------------------
    # Save-Module puts the module in a version folder: vendor\PSSQLite\1.1.0.
    # Sort on [version], not on text: as text '1.10.0' would come before '1.9.0'.
    $vendorPath = Join-Path -Path $script:PSBarModuleRoot -ChildPath 'vendor\PSSQLite'
    if (Test-Path -Path $vendorPath -PathType Container) {
        $vendorManifest = Get-ChildItem -Path $vendorPath -Directory -ErrorAction Stop |
            Where-Object { ($_.Name -as [version]) -and (Test-Path -Path (Join-Path -Path $_.FullName -ChildPath 'PSSQLite.psd1') -PathType Leaf) } |
            Sort-Object -Property { [version]$_.Name } -Descending |
            Select-Object -First 1 |
            ForEach-Object { Join-Path -Path $_.FullName -ChildPath 'PSSQLite.psd1' }

        if ($null -ne $vendorManifest) {
            try {
                Import-Module -Name $vendorManifest -ErrorAction Stop
                $script:PSBarSqliteAvailable = $true
                Write-Verbose "PSBar: PSSQLite loaded from $(Split-Path -Path $vendorManifest -Parent)."
            }
            catch {
                Write-Warning "PSBar: PSSQLite in the vendor folder could not be loaded, trying an installed version: $($_.Exception.Message)"
            }
        }
    }

    # --- 2. Installed on this machine (fallback) ------------------------------------------
    if (-not $script:PSBarSqliteAvailable) {
        $installed = @(Get-Module -ListAvailable -Name PSSQLite)
        if ($installed.Count -gt 0) {
            try {
                Import-Module -Name PSSQLite -ErrorAction Stop
                $script:PSBarSqliteAvailable = $true
                Write-Verbose 'PSBar: PSSQLite loaded from the installed modules.'
            }
            catch {
                Write-Warning "PSBar: PSSQLite is installed but could not be loaded: $($_.Exception.Message)"
            }
        }
    }

    if (-not $script:PSBarSqliteAvailable) {
        Write-Warning ("PSBar: PSSQLite was not found, the database functions are not available. " +
                       "Place it in the module with 'Save-Module -Name PSSQLite -Path " +
                       "$(Join-Path -Path $script:PSBarModuleRoot -ChildPath 'vendor')', or install it with " +
                       "'Install-Module -Name PSSQLite -Scope AllUsers'.")
    }

    return $script:PSBarSqliteAvailable
}
