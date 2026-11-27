function Resolve-PSBarConfigPath {
    <#
    .SYNOPSIS
        Returns the full path of the PSBar configuration file to use.

    .DESCRIPTION
        Looks for the configuration file in this order:
          1. the path given with -Path
          2. the path in the environment variable PSBAR_CONFIG
          3. $env:ProgramData\PSBar\PSBar.config.psd1

        Returns the first file that exists. A path that was given explicitly
        (-Path or PSBAR_CONFIG) but does not exist gives a warning before the
        next location is tried. When no file is found, throws an error that
        lists the three locations.

        Used by Get-PSBarConfig and Set-PSBarConfig, so both always work on
        the same file.

    .PARAMETER Path
        Optional path to a configuration file. Empty means: not given.

    .EXAMPLE
        Resolve-PSBarConfigPath

        Returns for example 'C:\ProgramData\PSBar\PSBar.config.psd1'.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [AllowEmptyString()]
        [string]$Path
    )

    $defaultPath = Join-Path -Path $env:ProgramData -ChildPath 'PSBar\PSBar.config.psd1'
    $candidates = @(
        [PSCustomObject]@{ Source = 'parameter -Path';                   Path = $Path }
        [PSCustomObject]@{ Source = 'environment variable PSBAR_CONFIG'; Path = $env:PSBAR_CONFIG }
        [PSCustomObject]@{ Source = 'default location';                  Path = $defaultPath }
    )

    foreach ($candidate in $candidates) {
        if ([string]::IsNullOrWhiteSpace($candidate.Path)) {
            continue
        }
        if (Test-Path -Path $candidate.Path -PathType Leaf) {
            $resolved = (Resolve-Path -Path $candidate.Path -ErrorAction Stop).ProviderPath
            Write-Verbose "Using PSBar configuration from $($candidate.Source): $resolved"
            return $resolved
        }
        # An explicitly given file that does not exist is probably a mistake.
        if ($candidate.Source -ne 'default location') {
            Write-Warning "PSBar configuration file from $($candidate.Source) not found: '$($candidate.Path)'. Trying the next location."
        }
    }

    $searched = foreach ($candidate in $candidates) {
        if ([string]::IsNullOrWhiteSpace($candidate.Path)) { $shown = '(not set)' } else { $shown = $candidate.Path }
        " - $($candidate.Source): $shown"
    }
    throw ("No PSBar configuration file found. Searched:`n" + ($searched -join "`n") +
           "`nCopy Config\PSBar.config.example.psd1 to one of these locations.")
}
