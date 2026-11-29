function Test-PSBarDependency {
    <#
    .SYNOPSIS
        Checks whether PSSQLite is available and loads it.

    .DESCRIPTION
        Called by PSBar.psm1 when the module is imported. Looks for PSSQLite:
          1. installed on this machine (Get-Module -ListAvailable)
          2. shipped with the module in PSBar\vendor\PSSQLite

        When PSSQLite is found it is imported and $script:PSBarSqliteAvailable
        becomes $true. When it is not found the module still loads, with one
        warning that explains how to install it: Get-Help and the
        configuration cmdlets keep working, only the database functions give
        an error.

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

    # --- 1. Installed on this machine -----------------------------------------------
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

    # --- 2. Shipped in the vendor folder ----------------------------------------------
    if (-not $script:PSBarSqliteAvailable) {
        $vendorPath = Join-Path -Path $script:PSBarModuleRoot -ChildPath 'vendor\PSSQLite'
        if (Test-Path -Path $vendorPath -PathType Container) {
            # Save-Module puts the module in a version folder, e.g. vendor\PSSQLite\1.1.0.
            $vendorManifest = Get-ChildItem -Path $vendorPath -Filter 'PSSQLite.psd1' -File -Recurse -ErrorAction Stop |
                Sort-Object -Property FullName -Descending |
                Select-Object -First 1
            if ($null -ne $vendorManifest) {
                try {
                    Import-Module -Name $vendorManifest.FullName -ErrorAction Stop
                    $script:PSBarSqliteAvailable = $true
                    Write-Verbose "PSBar: PSSQLite loaded from $($vendorManifest.DirectoryName)."
                }
                catch {
                    Write-Warning "PSBar: PSSQLite in the vendor folder could not be loaded: $($_.Exception.Message)"
                }
            }
        }
    }

    if (-not $script:PSBarSqliteAvailable) {
        Write-Warning ("PSBar: PSSQLite was not found, the database functions are not available. " +
                       "Install it with 'Install-Module -Name PSSQLite -Scope AllUsers', or place it in the module with " +
                       "'Save-Module -Name PSSQLite -Path $(Join-Path -Path $script:PSBarModuleRoot -ChildPath 'vendor')'.")
    }

    return $script:PSBarSqliteAvailable
}
