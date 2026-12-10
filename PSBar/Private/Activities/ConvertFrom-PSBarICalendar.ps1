function ConvertFrom-PSBarICalendar {
    <#
    .SYNOPSIS
        Reads the events (VEVENT) of an iCalendar text, as Outlook and Google
        Calendar export it.

    .DESCRIPTION
        A pure function: it only reads the text it gets, no file, no database.
        Returns one object per VEVENT with Summary, Location, Description,
        Uid, StartUtc, EndUtc (DateTime in UTC), AllDay, Recurring,
        Cancelled and Problem.

        What it handles (RFC 5545):

          Folded lines  A long line is split over several lines; every next
                        part starts with one space or tab. That space or tab
                        and the line break before it are removed, so the
                        parts form one line again.
          Parameters    NAME;PARAM=value;PARAM="quoted:value":VALUE. The value
                        starts after the first colon outside quotes.
          Escapes       \\ \; \, and \n in text values.
          Dates         VALUE=DATE (20261220): an all-day event, from local
                        midnight. Its DTEND is the day AFTER the last day.
          Date-times    20261220T140000Z     UTC
                        TZID=...:20261220T140000
                                             the time in that time zone: a
                                             Windows name (Outlook, 'Romance
                                             Standard Time') or a common IANA
                                             name (Google, 'Europe/Brussels')
                        20261220T140000      a floating time: local time
          DURATION      used when there is no DTEND (PT2H, P1D, ...)

        Not handled: a VTIMEZONE block is not read (the TZID name is looked
        up instead), and a recurring event (RRULE) is not expanded. An
        unknown time zone is read as local time; the object then has a
        Problem text, and so has an event without a start or without an end,
        so the caller can skip it with a clear message.

    .PARAMETER Content
        The full text of the .ics file.

    .EXAMPLE
        ConvertFrom-PSBarICalendar -Content (Get-Content -Path .\agenda.ics -Raw)

        Returns every event of agenda.ics.

    .EXAMPLE
        ConvertFrom-PSBarICalendar -Content $text | Where-Object { -not $_.Problem }

        Returns only the events that can be imported.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Content
    )

    # Common IANA names (Google Calendar) for Windows PowerShell 5.1, where
    # .NET Framework only knows the Windows names. PowerShell 7 can often find
    # an IANA name itself; this table is tried first on both.
    $ianaToWindows = @{
        'Europe/Brussels'   = 'Romance Standard Time'
        'Europe/Paris'      = 'Romance Standard Time'
        'Europe/Amsterdam'  = 'W. Europe Standard Time'
        'Europe/Berlin'     = 'W. Europe Standard Time'
        'Europe/Luxembourg' = 'W. Europe Standard Time'
        'Europe/London'     = 'GMT Standard Time'
        'UTC'               = 'UTC'
        'Etc/UTC'           = 'UTC'
        'GMT'               = 'UTC'
    }
    $culture = [Globalization.CultureInfo]::InvariantCulture

    # --- 1. Unfold: a line that starts with a space or tab belongs to the previous one.
    $unfolded = New-Object -TypeName 'System.Collections.Generic.List[string]'
    foreach ($line in ($Content -split "\r?\n")) {
        if (($line.Length -gt 0) -and (($line[0] -eq ' ') -or ($line[0] -eq "`t")) -and ($unfolded.Count -gt 0)) {
            $unfolded[$unfolded.Count - 1] = $unfolded[$unfolded.Count - 1] + $line.Substring(1)
        }
        elseif ($line.Length -gt 0) {
            $unfolded.Add($line)
        }
    }

    # --- Helpers ----------------------------------------------------------------------------
    # Splits 'NAME;P1=a;P2="b:c":value' into the name, the parameters and the value.
    $parseLine = {
        param ([string]$Text)
        $inQuotes = $false
        $colon = -1
        for ($i = 0; $i -lt $Text.Length; $i++) {
            if ($Text[$i] -eq '"') { $inQuotes = -not $inQuotes }
            elseif (($Text[$i] -eq ':') -and -not $inQuotes) { $colon = $i; break }
        }
        if ($colon -lt 0) { return $null }
        $head  = $Text.Substring(0, $colon)
        $parts = $head -split ';'
        $parameters = @{}
        foreach ($part in ($parts | Select-Object -Skip 1)) {
            $equals = $part.IndexOf('=')
            if ($equals -gt 0) {
                $parameters[$part.Substring(0, $equals).ToUpperInvariant()] = $part.Substring($equals + 1).Trim('"')
            }
        }
        @{ Name = $parts[0].ToUpperInvariant(); Parameters = $parameters; Value = $Text.Substring($colon + 1) }
    }

    $unescape = {
        param ([string]$Text)
        $builder = New-Object -TypeName System.Text.StringBuilder
        for ($i = 0; $i -lt $Text.Length; $i++) {
            if (($Text[$i] -eq '\') -and ($i + 1 -lt $Text.Length)) {
                $next = $Text[$i + 1]
                if (($next -eq 'n') -or ($next -eq 'N')) { $null = $builder.Append("`n") }
                else { $null = $builder.Append($next) }
                $i++
            }
            else {
                $null = $builder.Append($Text[$i])
            }
        }
        $builder.ToString().Trim()
    }

    # Returns @{ Utc = <DateTime UTC>; AllDay = $bool; Problem = $text or $null }.
    $parseTime = {
        param ($Property)
        $value = $Property.Value.Trim()
        $isDate = ($Property.Parameters['VALUE'] -eq 'DATE') -or ($value -match '^\d{8}$')
        if ($isDate) {
            $day = [datetime]::ParseExact($value.Substring(0, 8), 'yyyyMMdd', $culture)
            $local = [DateTime]::SpecifyKind($day, [DateTimeKind]::Local)
            return @{ Utc = $local.ToUniversalTime(); AllDay = $true; Problem = $null }
        }
        if ($value -notmatch '^(\d{8}T\d{6})(Z?)$') {
            return @{ Utc = $null; AllDay = $false; Problem = "unreadable time '$value'" }
        }
        $moment = [datetime]::ParseExact($Matches[1], "yyyyMMdd'T'HHmmss", $culture)
        if ($Matches[2] -eq 'Z') {
            return @{ Utc = [DateTime]::SpecifyKind($moment, [DateTimeKind]::Utc); AllDay = $false; Problem = $null }
        }
        $zoneName = $Property.Parameters['TZID']
        if ([string]::IsNullOrEmpty($zoneName)) {
            # A floating time: the local time wherever the calendar is used.
            return @{ Utc = [DateTime]::SpecifyKind($moment, [DateTimeKind]::Local).ToUniversalTime(); AllDay = $false; Problem = $null }
        }
        $zone = $null
        foreach ($candidate in @($ianaToWindows[$zoneName], $zoneName)) {
            if ([string]::IsNullOrEmpty($candidate)) { continue }
            try {
                $zone = [TimeZoneInfo]::FindSystemTimeZoneById($candidate)
                break
            }
            catch {
                $zone = $null
            }
        }
        if ($null -eq $zone) {
            return @{
                Utc     = [DateTime]::SpecifyKind($moment, [DateTimeKind]::Local).ToUniversalTime()
                AllDay  = $false
                Problem = "unknown time zone '$zoneName', read as local time"
            }
        }
        $unspecified = [DateTime]::SpecifyKind($moment, [DateTimeKind]::Unspecified)
        @{ Utc = [TimeZoneInfo]::ConvertTimeToUtc($unspecified, $zone); AllDay = $false; Problem = $null }
    }

    # --- 2. The events ----------------------------------------------------------------------
    $current = $null
    $nested  = 0
    foreach ($line in $unfolded) {
        if ($line -ieq 'BEGIN:VEVENT') {
            $current = @{ Properties = @{} }
            $nested  = 0
            continue
        }
        if ($null -eq $current) { continue }
        # A block inside the event (VALARM) has its own properties, such as
        # its own DESCRIPTION: skip it.
        if ($line -match '^(?i)BEGIN:') { $nested++; continue }
        if (($nested -gt 0) -and ($line -match '^(?i)END:')) { $nested--; continue }
        if ($nested -gt 0) { continue }
        if ($line -ieq 'END:VEVENT') {
            $properties = $current.Properties
            $problems   = New-Object -TypeName 'System.Collections.Generic.List[string]'
            $start = $null; $end = $null; $allDay = $false

            if ($properties.ContainsKey('DTSTART')) {
                $parsed = & $parseTime $properties['DTSTART']
                $start  = $parsed.Utc
                $allDay = $parsed.AllDay
                if ($parsed.Problem) { $problems.Add("DTSTART: $($parsed.Problem)") }
            }
            else {
                $problems.Add('no DTSTART')
            }

            if ($properties.ContainsKey('DTEND')) {
                $parsed = & $parseTime $properties['DTEND']
                $end = $parsed.Utc
                if ($parsed.Problem) { $problems.Add("DTEND: $($parsed.Problem)") }
            }
            elseif ($properties.ContainsKey('DURATION') -and ($null -ne $start)) {
                try {
                    $end = $start.Add([System.Xml.XmlConvert]::ToTimeSpan($properties['DURATION'].Value.Trim()))
                }
                catch {
                    $problems.Add("unreadable DURATION '$($properties['DURATION'].Value)'")
                }
            }
            elseif ($allDay -and ($null -ne $start)) {
                # An all-day event without DTEND lasts one day.
                $end = $start.AddDays(1)
            }
            else {
                $problems.Add('no DTEND or DURATION')
            }

            if (($null -ne $start) -and ($null -ne $end) -and ($end -le $start)) {
                $problems.Add('the end is not after the start')
            }

            $text = @{}
            foreach ($name in 'SUMMARY', 'LOCATION', 'DESCRIPTION', 'UID') {
                $text[$name] = ''
                if ($properties.ContainsKey($name)) { $text[$name] = & $unescape $properties[$name].Value }
            }
            $status = ''
            if ($properties.ContainsKey('STATUS')) { $status = $properties['STATUS'].Value.Trim().ToUpperInvariant() }

            $problem = $null
            if ($problems.Count -gt 0) { $problem = $problems -join '; ' }
            [PSCustomObject]@{
                Summary     = $text['SUMMARY']
                Location    = $text['LOCATION']
                Description = $text['DESCRIPTION']
                Uid         = $text['UID']
                StartUtc    = $start
                EndUtc      = $end
                AllDay      = $allDay
                Recurring   = $properties.ContainsKey('RRULE')
                Cancelled   = ($status -eq 'CANCELLED')
                Problem     = $problem
            }
            $current = $null
            continue
        }

        $property = & $parseLine $line
        # The first occurrence of a property counts.
        if (($null -ne $property) -and -not $current.Properties.ContainsKey($property.Name)) {
            $current.Properties[$property.Name] = $property
        }
    }
}
