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
        environment variables written as %NAME% in DataPath and LogPath are
        expanded, and the result is validated with Test-PSBarConfig.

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
    $defaultPath = Join-Path -Path $env:ProgramData -ChildPath 'PSBar\PSBar.config.psd1'
    $candidates = @(
        [PSCustomObject]@{ Source = 'parameter -Path';                   Path = $Path }
        [PSCustomObject]@{ Source = 'environment variable PSBAR_CONFIG'; Path = $env:PSBAR_CONFIG }
        [PSCustomObject]@{ Source = 'default location';                  Path = $defaultPath }
    )

    $configFile = $null
    foreach ($candidate in $candidates) {
        if ([string]::IsNullOrWhiteSpace($candidate.Path)) {
            continue
        }
        if (Test-Path -Path $candidate.Path -PathType Leaf) {
            $configFile = (Resolve-Path -Path $candidate.Path -ErrorAction Stop).ProviderPath
            Write-Verbose "Using PSBar configuration from $($candidate.Source): $configFile"
            break
        }
        # An explicitly given file that does not exist is probably a mistake.
        if ($candidate.Source -ne 'default location') {
            Write-Warning "PSBar configuration file from $($candidate.Source) not found: '$($candidate.Path)'. Trying the next location."
        }
    }

    if ($null -eq $configFile) {
        $searched = foreach ($candidate in $candidates) {
            if ([string]::IsNullOrWhiteSpace($candidate.Path)) { $shown = '(not set)' } else { $shown = $candidate.Path }
            " - $($candidate.Source): $shown"
        }
        throw ("No PSBar configuration file found. Searched:`n" + ($searched -join "`n") +
               "`nCopy Config\PSBar.config.example.psd1 to one of these locations.")
    }

    # --- Load -----------------------------------------------------------------------
    try {
        $config = Import-PowerShellDataFile -Path $configFile -ErrorAction Stop
    }
    catch {
        throw "Could not read PSBar configuration file '$configFile': $($_.Exception.Message)"
    }

    # A data file cannot contain variables, so paths use %NAME% instead.
    foreach ($key in @('DataPath', 'LogPath')) {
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
