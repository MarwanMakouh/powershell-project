function Test-PSBarConfig {
    <#
    .SYNOPSIS
        Validates a PSBar configuration hashtable.

    .DESCRIPTION
        Checks that all required keys exist, that every value has the right
        type, that HostRole and LogLevel have a valid value, that LocationName
        is filled in when HostRole is 'Endpoint', and that the nested values
        (Endpoints, Roles, Mail) are complete.

        All problems are collected first, so one run shows every mistake.
        Returns $true when the configuration is valid. When it is not, it
        writes one error that lists every problem with the key it is about,
        and returns $false. Use -ErrorAction Stop to turn that into an
        exception.

        Unknown keys are not an error, but give a warning: they are often a
        typo in a key name.

    .PARAMETER Config
        The configuration hashtable, for example the result of
        Import-PowerShellDataFile.

    .EXAMPLE
        $config = Import-PowerShellDataFile -Path .\Config\PSBar.config.example.psd1
        Test-PSBarConfig -Config $config

        Returns $true for a valid configuration.

    .EXAMPLE
        Test-PSBarConfig -Config @{ HostRole = 'Endpoint' } -ErrorAction Stop

        Throws an error that lists the missing keys and the empty LocationName.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [hashtable]$Config
    )

    $problems = New-Object -TypeName 'System.Collections.Generic.List[string]'

    $validHostRoles = @('Central', 'Endpoint')
    $validLogLevels = @('Debug', 'Info', 'Warning', 'Error')
    $requiredRoles  = @('Teller', 'Manager', 'Admin')

    # Every required key with its expected type.
    $schema = [ordered]@{
        HostRole                  = [string]
        LocationName              = [string]
        DataPath                  = [string]
        LogPath                   = [string]
        LogLevel                  = [string]
        EventLogSource            = [string]
        ThrottleLimit             = [int]
        ClockSkewThresholdSeconds = [int]
        Endpoints                 = [array]
        Roles                     = [hashtable]
        Mail                      = [hashtable]
    }

    # --- Presence and type of every key -------------------------------------------
    # Only keys that pass this check get the detailed checks below.
    $typeOk = @{}
    foreach ($key in $schema.Keys) {
        $expectedType = $schema[$key]
        if (-not $Config.ContainsKey($key)) {
            $problems.Add("Key '$key' is missing.")
        }
        elseif (($null -eq $Config[$key]) -or -not ($Config[$key] -is $expectedType)) {
            if ($null -eq $Config[$key]) { $actual = 'null' } else { $actual = $Config[$key].GetType().Name }
            $hint = ''
            if ($expectedType -eq [array]) { $hint = ' Use @( ... ), also for a single entry.' }
            $problems.Add("Key '$key' must be of type $($expectedType.Name), found $actual.$hint")
        }
        else {
            $typeOk[$key] = $true
        }
    }

    foreach ($key in $Config.Keys) {
        if (-not $schema.Contains($key)) {
            Write-Warning "PSBar configuration: unknown key '$key' is ignored. Is it a typo?"
        }
    }

    # --- Values -------------------------------------------------------------------
    if ($typeOk['HostRole'] -and ($validHostRoles -notcontains $Config.HostRole)) {
        $problems.Add("Key 'HostRole' has invalid value '$($Config.HostRole)'. Valid values: $($validHostRoles -join ', ').")
    }

    if ($typeOk['LogLevel'] -and ($validLogLevels -notcontains $Config.LogLevel)) {
        $problems.Add("Key 'LogLevel' has invalid value '$($Config.LogLevel)'. Valid values: $($validLogLevels -join ', ').")
    }

    if ($typeOk['HostRole'] -and $typeOk['LocationName'] -and
        ($Config.HostRole -eq 'Endpoint') -and [string]::IsNullOrWhiteSpace($Config.LocationName)) {
        $problems.Add("Key 'LocationName' must be filled in when HostRole is 'Endpoint'.")
    }

    foreach ($key in @('DataPath', 'LogPath', 'EventLogSource')) {
        if ($typeOk[$key] -and [string]::IsNullOrWhiteSpace($Config[$key])) {
            $problems.Add("Key '$key' cannot be empty.")
        }
    }

    if ($typeOk['ThrottleLimit'] -and ($Config.ThrottleLimit -lt 1)) {
        $problems.Add("Key 'ThrottleLimit' must be 1 or more, found $($Config.ThrottleLimit).")
    }

    if ($typeOk['ClockSkewThresholdSeconds'] -and ($Config.ClockSkewThresholdSeconds -lt 1)) {
        $problems.Add("Key 'ClockSkewThresholdSeconds' must be 1 or more, found $($Config.ClockSkewThresholdSeconds).")
    }

    # --- Endpoints ------------------------------------------------------------------
    if ($typeOk['Endpoints']) {
        $seenHosts = @{}
        for ($i = 0; $i -lt $Config.Endpoints.Count; $i++) {
            $endpoint = $Config.Endpoints[$i]
            if (-not ($endpoint -is [hashtable])) {
                $problems.Add("Key 'Endpoints[$i]' must be a hashtable with HostName and LocationName.")
                continue
            }
            foreach ($field in @('HostName', 'LocationName')) {
                if (-not ($endpoint[$field] -is [string]) -or [string]::IsNullOrWhiteSpace($endpoint[$field])) {
                    $problems.Add("Key 'Endpoints[$i].$field' is missing or empty.")
                }
            }
            if ($endpoint['HostName'] -is [string]) {
                if ($seenHosts.ContainsKey($endpoint.HostName)) {
                    $problems.Add("Key 'Endpoints[$i].HostName': '$($endpoint.HostName)' appears more than once.")
                }
                $seenHosts[$endpoint.HostName] = $true
            }
        }
    }

    # --- Roles ----------------------------------------------------------------------
    if ($typeOk['Roles']) {
        foreach ($role in $requiredRoles) {
            if (-not $Config.Roles.ContainsKey($role)) {
                $problems.Add("Key 'Roles.$role' is missing.")
                continue
            }
            # A single group may be written without @( ); accept both.
            $groups = @($Config.Roles[$role])
            $invalid = @($groups | Where-Object { -not ($_ -is [string]) -or [string]::IsNullOrWhiteSpace($_) })
            if (($groups.Count -eq 0) -or ($invalid.Count -gt 0)) {
                $problems.Add("Key 'Roles.$role' must contain one or more group names, for example @('BAR\PSBar-Tellers').")
            }
        }
    }

    # --- Mail -----------------------------------------------------------------------
    if ($typeOk['Mail']) {
        foreach ($field in @('SmtpServer', 'From')) {
            if (-not ($Config.Mail[$field] -is [string]) -or [string]::IsNullOrWhiteSpace($Config.Mail[$field])) {
                $problems.Add("Key 'Mail.$field' is missing or empty.")
            }
        }
        $port = $Config.Mail['Port']
        if (-not ($port -is [int]) -or ($port -lt 1) -or ($port -gt 65535)) {
            $problems.Add("Key 'Mail.Port' must be a number from 1 to 65535.")
        }
    }

    # --- Result ---------------------------------------------------------------------
    if ($problems.Count -gt 0) {
        $message = "Invalid PSBar configuration:`n - " + ($problems -join "`n - ")
        Write-Error -Message $message -Category InvalidData -TargetObject $Config
        return $false
    }

    Write-Verbose 'PSBar configuration is valid.'
    return $true
}
