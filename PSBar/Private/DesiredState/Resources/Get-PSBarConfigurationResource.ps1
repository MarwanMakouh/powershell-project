function Get-PSBarConfigurationResource {
    <#
    .SYNOPSIS
        Desired state resource Configuration: the configuration file of the
        bar location is the one the central host generates for it.

    .DESCRIPTION
        Severity Critical: the configuration holds the location, the paths
        and the roles; a wrong file makes the bar location act as another
        location, or not at all.

          Get   reads %ProgramData%\PSBar\PSBar.config.psd1 on the bar
                location and computes the SHA256 hash of its content, the
                same way as Get-PSBarConfigurationHash: without comment
                lines, empty lines and spaces at the end of a line, with LF
                between the lines. The comments hold the time of writing,
                which must not count as drift. The code is repeated here, not
                called, because the PSBar module on the bar location may be
                missing or outdated; the unit tests check that both give the
                same hash.
          Test  the file exists and its hash equals ConfigurationHash of the
                desired state.
          Set   writes ConfigurationText of the desired state, as
                Install-PSBar does: first to a temporary file that must read
                back as a data file, then the old file is kept as .bak and
                replaced. UTF-8, like Install-PSBar.

        See Get-PSBarDesiredStateResource for the contract.

    .EXAMPLE
        $resource = Get-PSBarConfigurationResource
        & $resource.Test $desired (Invoke-Command -ComputerName PSBAR-CAFE -ScriptBlock $resource.Get -ArgumentList $desired)

        Returns $true when the configuration of the cafetaria is as desired.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param ()

    @{
        Name      = 'Configuration'
        Severity  = 'Critical'
        SetRunsOn = 'Host'

        Get       = {
            param ($Desired)
            # Same parameters for every resource; this Get needs no desired value.
            $null = $Desired
            $path = Join-Path -Path $env:ProgramData -ChildPath 'PSBar\PSBar.config.psd1'
            $exists = Test-Path -LiteralPath $path -PathType Leaf
            $hash = $null
            if ($exists) {
                # ReadAllText removes a byte order mark and reads UTF-8.
                $text = [System.IO.File]::ReadAllText($path)
                # The same steps as Get-PSBarConfigurationHash.
                $content = @(foreach ($line in ($text.TrimStart([char]0xFEFF) -split "`r?`n")) {
                        $trimmed = $line.TrimEnd()
                        if ($trimmed.Trim().Length -eq 0) { continue }
                        if ($trimmed.TrimStart().StartsWith('#')) { continue }
                        $trimmed
                    }) -join "`n"
                $sha256 = [System.Security.Cryptography.SHA256]::Create()
                try {
                    $bytes = $sha256.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($content))
                }
                finally {
                    $sha256.Dispose()
                }
                $hash = ([BitConverter]::ToString($bytes)) -replace '-', ''
            }
            New-Object -TypeName PSObject -Property @{
                Path   = $path
                Exists = $exists
                Hash   = $hash
            }
        }

        Test      = {
            param ($Desired, $Actual)
            ([bool]$Actual.Exists) -and ([string]$Actual.Hash -eq [string]$Desired.ConfigurationHash)
        }

        Set       = {
            param ($Desired)
            $folder = Join-Path -Path $env:ProgramData -ChildPath 'PSBar'
            $path   = Join-Path -Path $folder -ChildPath 'PSBar.config.psd1'
            $temp   = "$path.tmp"
            if (-not (Test-Path -LiteralPath $folder -PathType Container)) {
                $null = New-Item -Path $folder -ItemType Directory -Force -ErrorAction Stop
            }
            Set-Content -LiteralPath $temp -Value $Desired.ConfigurationText -Encoding UTF8 -ErrorAction Stop
            try {
                # A file that does not read back is never put in place.
                $null = Import-PowerShellDataFile -Path $temp -ErrorAction Stop
                if (Test-Path -LiteralPath $path -PathType Leaf) {
                    Copy-Item -LiteralPath $path -Destination "$path.bak" -Force -ErrorAction Stop
                }
                Move-Item -LiteralPath $temp -Destination $path -Force -ErrorAction Stop
            }
            finally {
                Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue
            }
        }

        Report    = {
            param ($Desired, $Actual)
            $short = { param ($hash) if ($hash) { ([string]$hash).Substring(0, [math]::Min(12, ([string]$hash).Length)) } }
            $found = 'unknown'
            if ($null -ne $Actual) {
                if (-not $Actual.Exists) { $found = "no configuration file ($($Actual.Path))" }
                else { $found = "content with hash $(& $short $Actual.Hash)..." }
            }
            @{ Expected = "the generated configuration, hash $(& $short $Desired.ConfigurationHash)..."; Actual = $found }
        }
    }
}
