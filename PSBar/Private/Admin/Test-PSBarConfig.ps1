function Test-PSBarConfig {
    <#
    .SYNOPSIS
        Validates a PSBar configuration hashtable.

    .DESCRIPTION
        Checks that all required keys exist, that every value has the right
        type, that HostRole and LogLevel have a valid value, that LocationName
        and LocationId are filled in when HostRole is 'Endpoint', that
        LocationId is a valid GUID, that Categories is a list of unique names,
        and that the nested values (Endpoints, Roles, Mail) are complete.

        The optional keys (see Get-PSBarConfigDefault) may be left out. When
        they are present they must be whole numbers in range:
        SyncBatchSize from 1 to 10000, StaleSyncHours from 1 to 8760 (a year),
        BackupRetentionDays from 1 to 365.
        ExportPath must be a non-empty folder, ServiceAccount an account as
        DOMAIN\name (for example 'BAR\svc-psbar'), ScheduleTime a time as
        HH:mm, ProposalDays a list of English day names (each once; empty
        means never).

        Mail: From is always needed and must be a mail address.
        DeliveryMethod is 'Smtp' (default) or 'PickupDirectory'. With Smtp,
        SmtpServer and Port (1-65535) are needed; with PickupDirectory, the
        folder in PickupDirectory. UseSsl ($true or $false), To (the mail
        address of the person responsible for orders) and CredentialName (a
        credential stored with Save-PSBarCredential) are optional, but are
        checked when present.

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

        Throws an error that lists the missing keys and the empty LocationName
        and LocationId.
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
        LocationId                = [string]
        DataPath                  = [string]
        LogPath                   = [string]
        LogLevel                  = [string]
        EventLogSource            = [string]
        ThrottleLimit             = [int]
        ClockSkewThresholdSeconds = [int]
        Categories                = [array]
        Endpoints                 = [array]
        Roles                     = [hashtable]
        Mail                      = [hashtable]
    }

    # Optional keys: allowed range. Their defaults are in Get-PSBarConfigDefault.
    $optional = [ordered]@{
        SyncBatchSize  = @{ Minimum = 1; Maximum = 10000 }
        StaleSyncHours = @{ Minimum = 1; Maximum = 8760 }
        BackupRetentionDays = @{ Minimum = 1; Maximum = 365 }
    }
    # Optional text keys. ExportPath has a default; ServiceAccount has none.
    $optionalText = @('ExportPath', 'ServiceAccount', 'ScheduleTime', 'ProposalDays', 'ActivityLearningRate', 'EndpointSource', 'EndpointGroup')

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
        if (-not $schema.Contains($key) -and -not $optional.Contains($key) -and ($optionalText -notcontains $key)) {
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

    # LocationId: required on an endpoint (filled in by Install-PSBar), may be
    # empty on the central host, and when filled in it must be a real GUID.
    if ($typeOk['LocationId']) {
        $locationId = $Config.LocationId
        if ([string]::IsNullOrWhiteSpace($locationId)) {
            if ($typeOk['HostRole'] -and ($Config.HostRole -eq 'Endpoint')) {
                $problems.Add("Key 'LocationId' must be filled in when HostRole is 'Endpoint' (a GUID, set by Install-PSBar).")
            }
        }
        else {
            $parsedId = [guid]::Empty
            if (-not [guid]::TryParse($locationId, [ref]$parsedId)) {
                $problems.Add("Key 'LocationId' has invalid value '$locationId'. Expected a GUID, for example '$([guid]::NewGuid())'.")
            }
            elseif ($parsedId -eq [guid]::Empty) {
                $problems.Add("Key 'LocationId' cannot be the empty GUID '$([guid]::Empty)'.")
            }
        }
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

    # --- Optional keys --------------------------------------------------------------
    foreach ($key in $optional.Keys) {
        if (-not $Config.ContainsKey($key)) { continue }
        $value   = $Config[$key]
        $minimum = $optional[$key].Minimum
        $maximum = $optional[$key].Maximum
        if (-not ($value -is [int]) -or ($value -lt $minimum) -or ($value -gt $maximum)) {
            if ($null -eq $value) { $shown = 'null' } else { $shown = "'$value'" }
            $problems.Add("Key '$key' must be a whole number from $minimum to $maximum, found $shown.")
        }
    }

    if ($Config.ContainsKey('ExportPath') -and (-not ($Config.ExportPath -is [string]) -or [string]::IsNullOrWhiteSpace($Config.ExportPath))) {
        $problems.Add("Key 'ExportPath' must be a folder, for example '%ProgramData%\PSBar\export'.")
    }
    # DOMAIN\name: exactly one backslash, with a name on both sides and no
    # spaces at the start or the end.
    if ($Config.ContainsKey('ServiceAccount') -and
        (-not ($Config.ServiceAccount -is [string]) -or ($Config.ServiceAccount -notmatch '^[^\\\s][^\\]*\\[^\\\s]([^\\]*[^\\\s])?$'))) {
        $problems.Add("Key 'ServiceAccount' must be an account as DOMAIN\name, for example 'BAR\svc-psbar'; found '$($Config.ServiceAccount)'.")
    }

    # ActivityLearningRate: alpha of the exponential smoothing of the activity
    # factors, greater than 0 and at most 1. A number, also written as 0.3.
    if ($Config.ContainsKey('ActivityLearningRate')) {
        $rate = $Config.ActivityLearningRate
        if (-not (($rate -is [double]) -or ($rate -is [decimal]) -or ($rate -is [int])) -or ($rate -le 0) -or ($rate -gt 1)) {
            $problems.Add("Key 'ActivityLearningRate' must be a number greater than 0 and at most 1, for example 0.3; found '$rate'.")
        }
    }

    # EndpointSource: where the list of bar locations comes from (version 1.2.0).
    if ($Config.ContainsKey('EndpointSource') -and
        (-not ($Config.EndpointSource -is [string]) -or (@('Config', 'ADGroup') -notcontains $Config.EndpointSource))) {
        $problems.Add("Key 'EndpointSource' must be 'Config' or 'ADGroup'; found '$($Config.EndpointSource)'.")
    }
    # EndpointGroup: the name (sAMAccountName) of an AD group, without the
    # domain: letters, digits, space, dot, hyphen and underscore, at most 64.
    # It goes into an LDAP filter, so nothing else is allowed.
    if ($Config.ContainsKey('EndpointGroup') -and
        (-not ($Config.EndpointGroup -is [string]) -or ($Config.EndpointGroup -notmatch '^[A-Za-z0-9][A-Za-z0-9 ._-]{0,63}$'))) {
        $problems.Add("Key 'EndpointGroup' must be the name of an AD group without the domain, for example 'PSBar-Endpoints'; found '$($Config.EndpointGroup)'.")
    }

    # ScheduleTime: a time of day as HH:mm, 24 hours.
    if ($Config.ContainsKey('ScheduleTime') -and
        (-not ($Config.ScheduleTime -is [string]) -or ($Config.ScheduleTime -notmatch '^([01][0-9]|2[0-3]):[0-5][0-9]$'))) {
        $problems.Add("Key 'ScheduleTime' must be a time as HH:mm (24 hours), for example '02:30'; found '$($Config.ScheduleTime)'.")
    }
    # ProposalDays: English day names, each once. An empty list means never.
    if ($Config.ContainsKey('ProposalDays')) {
        $dayNames = [Enum]::GetNames([DayOfWeek])
        if (-not ($Config.ProposalDays -is [array])) {
            $problems.Add("Key 'ProposalDays' must be a list of days, for example @('Monday'). Use @( ... ), also for a single day.")
        }
        else {
            $seenDays = @{}
            foreach ($day in $Config.ProposalDays) {
                if (-not ($day -is [string]) -or ($dayNames -notcontains $day)) {
                    $problems.Add("Key 'ProposalDays': '$day' is not a day. Valid values: $($dayNames -join ', ').")
                }
                elseif ($seenDays.ContainsKey($day)) {
                    $problems.Add("Key 'ProposalDays': '$day' appears more than once.")
                }
                else {
                    $seenDays[$day] = $true
                }
            }
        }
    }

    # --- Categories -----------------------------------------------------------------
    if ($typeOk['Categories']) {
        if ($Config.Categories.Count -eq 0) {
            $problems.Add("Key 'Categories' must contain at least one category.")
        }
        $seenCategories = @{}   # a hashtable compares keys case-insensitively
        for ($i = 0; $i -lt $Config.Categories.Count; $i++) {
            $category = $Config.Categories[$i]
            if (-not ($category -is [string]) -or [string]::IsNullOrWhiteSpace($category)) {
                $problems.Add("Key 'Categories[$i]' must be a non-empty name.")
                continue
            }
            if ($seenCategories.ContainsKey($category)) {
                $problems.Add("Key 'Categories[$i]': '$category' appears more than once.")
            }
            $seenCategories[$category] = $true
        }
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
    # DeliveryMethod, UseSsl, To and PickupDirectory came later and are
    # optional, so an older configuration with only SmtpServer, Port and
    # From stays valid. DeliveryMethod defaults to 'Smtp', UseSsl to $false.
    if ($typeOk['Mail']) {
        $mail = $Config.Mail
        # $true when the text is one valid mail address, such as 'psbar@bar.lab'.
        $isAddress = {
            param ($value)
            if (-not ($value -is [string]) -or [string]::IsNullOrWhiteSpace($value)) { return $false }
            try {
                $parsed = New-Object -TypeName System.Net.Mail.MailAddress -ArgumentList $value
                return ($parsed.Address -eq $value.Trim())
            }
            catch {
                return $false
            }
        }

        $method = 'Smtp'
        if ($mail.ContainsKey('DeliveryMethod')) {
            if (@('Smtp', 'PickupDirectory') -notcontains [string]$mail.DeliveryMethod) {
                $problems.Add("Key 'Mail.DeliveryMethod' has invalid value '$($mail.DeliveryMethod)'. Allowed: Smtp, PickupDirectory.")
                $method = $null
            }
            else {
                $method = [string]$mail.DeliveryMethod
            }
        }

        # SmtpServer and Port are needed to send; for PickupDirectory only when filled in.
        if (($method -eq 'Smtp') -or $mail.ContainsKey('SmtpServer')) {
            if (-not ($mail['SmtpServer'] -is [string]) -or [string]::IsNullOrWhiteSpace($mail['SmtpServer'])) {
                $problems.Add("Key 'Mail.SmtpServer' is missing or empty.")
            }
        }
        if (($method -eq 'Smtp') -or $mail.ContainsKey('Port')) {
            $port = $mail['Port']
            if (-not ($port -is [int]) -or ($port -lt 1) -or ($port -gt 65535)) {
                $problems.Add("Key 'Mail.Port' must be a number from 1 to 65535.")
            }
        }
        if (($method -eq 'PickupDirectory') -or $mail.ContainsKey('PickupDirectory')) {
            if (-not ($mail['PickupDirectory'] -is [string]) -or [string]::IsNullOrWhiteSpace($mail['PickupDirectory'])) {
                $problems.Add("Key 'Mail.PickupDirectory' must be the folder for the .eml files when DeliveryMethod is 'PickupDirectory'.")
            }
        }
        if ($mail.ContainsKey('UseSsl') -and -not ($mail['UseSsl'] -is [bool])) {
            $problems.Add("Key 'Mail.UseSsl' must be `$true or `$false.")
        }

        if ([string]::IsNullOrWhiteSpace([string]$mail['From'])) {
            $problems.Add("Key 'Mail.From' is missing or empty.")
        }
        elseif (-not (& $isAddress $mail['From'])) {
            $problems.Add("Key 'Mail.From' must be one mail address, for example 'psbar@bar.lab'; got '$($mail['From'])'.")
        }
        if ($mail.ContainsKey('CredentialName') -and
            (-not ($mail['CredentialName'] -is [string]) -or ($mail['CredentialName'] -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$'))) {
            $problems.Add("Key 'Mail.CredentialName' must be the name of a credential stored with Save-PSBarCredential (letters, digits, '.', '-', '_'); got '$($mail['CredentialName'])'.")
        }
        if ($mail.ContainsKey('To') -and -not (& $isAddress $mail['To'])) {
            $problems.Add("Key 'Mail.To' must be one mail address, for example 'manager@bar.lab'; got '$($mail['To'])'.")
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
