function Get-PSBarConfig {
    <#
    .SYNOPSIS
        Returns the PSBar configuration of this machine.

    .DESCRIPTION
        Looks for the configuration file in this order:
          1. the path given with -Path
          2. the path in the environment variable PSBAR_CONFIG
          3. $env:ProgramData\PSBar\PSBar.config.psd1

        The first file that exists is loaded with Import-PowerShellDataFile,
        optional keys that are missing get their default value
        (Get-PSBarConfigDefault), environment variables written as %NAME% in
        DataPath, LogPath and ExportPath are expanded, and the result is
        validated with Test-PSBarConfig.

        The configuration is cached for the rest of the session. Later calls
        return the cached version without reading the file again, unless
        -Force or -Path is used.

        The result is always a copy: changing it does not change the cache.

    .PARAMETER Path
        Path to a configuration file. Always reads this file and replaces the
        cache.

    .PARAMETER Force
        Reads the configuration file again, even when a cached configuration
        exists. Use this after changing the file.

    .EXAMPLE
        Get-PSBarConfig

        Returns the configuration, from the cache or from the first file found.

    .EXAMPLE
        Get-PSBarConfig -Path .\Config\PSBar.config.example.psd1 -Verbose

        Loads and validates the example configuration, and shows which file
        was used.

    .EXAMPLE
        Get-PSBarConfig -Force

        Reloads the configuration file after it was changed.

    .NOTES
        Role:     None: every PSBar command reads the configuration, also
                  the role check itself.
        Runs on:  The central host or a bar location.
        Changes:  Nothing, the file is only read.

        The cache is part of the loaded module, so Import-Module PSBar
        -Force also clears it.

    .LINK
        about_PSBar
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param (
        [ValidateNotNullOrEmpty()]
        [string]$Path,

        [switch]$Force
    )

    # --- Cache ----------------------------------------------------------------------
    $usePathParameter = $PSBoundParameters.ContainsKey('Path')
    if (($null -ne $script:PSBarConfig) -and -not $Force -and -not $usePathParameter) {
        Write-Verbose 'Returning cached PSBar configuration.'
        return (Copy-PSBarData -InputObject $script:PSBarConfig)
    }

    # --- Find the file --------------------------------------------------------------
    $configFile = Resolve-PSBarConfigPath -Path $Path

    # --- Load -----------------------------------------------------------------------
    try {
        $config = Import-PowerShellDataFile -Path $configFile -ErrorAction Stop
    }
    catch {
        throw "Could not read PSBar configuration file '$configFile': $($_.Exception.Message)"
    }

    # Optional keys that are not in the file get their default value, so a
    # file written before such a key existed stays valid.
    $defaults = Get-PSBarConfigDefault
    foreach ($key in $defaults.Keys) {
        if (-not $config.ContainsKey($key)) {
            $config[$key] = $defaults[$key]
        }
    }

    # A data file cannot contain variables, so paths use %NAME% instead. After
    # the defaults, because the default ExportPath contains %ProgramData%.
    foreach ($key in @('DataPath', 'LogPath', 'ExportPath')) {
        if ($config[$key] -is [string]) {
            $config[$key] = [Environment]::ExpandEnvironmentVariables($config[$key])
        }
    }

    # --- Validate -------------------------------------------------------------------
    try {
        $null = Test-PSBarConfig -Config $config -ErrorAction Stop
    }
    catch {
        throw "PSBar configuration file '$configFile' is invalid. $($_.Exception.Message)"
    }

    # --- Cache and return a copy -----------------------------------------------------
    $script:PSBarConfig = $config
    return (Copy-PSBarData -InputObject $script:PSBarConfig)
}
