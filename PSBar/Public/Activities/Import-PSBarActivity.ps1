function Import-PSBarActivity {
    <#
    .SYNOPSIS
        Imports activities from an iCalendar file (.ics), as Outlook and
        Google Calendar export it.

    .DESCRIPTION
        Reads every event (VEVENT) of the file with its SUMMARY, DTSTART,
        DTEND and LOCATION, and adds it to the calendar with
        New-PSBarActivity. ConvertFrom-PSBarICalendar reads the file: folded
        lines, dates with and without a time, and time zones (see there).

        The activity type comes from -TypeMapping: a keyword that appears in
        the SUMMARY of the event (upper and lower case do not count) gives the
        type. When several keywords match, the longest one wins, so
        'familiedag' beats 'dag'.

        The location comes from LOCATION: the name of a PSBar location
        ('Cafetaria'). An event without LOCATION applies to all locations.

        Skipped, each with a warning that names the event:
          - an event without a matching keyword
          - an event that exists already: an activity with the same name and
            the same start (so importing the same file twice adds nothing)
          - an event whose LOCATION is not a PSBar location
          - a cancelled event (STATUS:CANCELLED)
          - a recurring event (RRULE): its occurrences are not expanded
          - an event without a usable start or end

        The name of the activity is the SUMMARY (cut to 100 characters), its
        notes the DESCRIPTION (cut to 500). Supports -WhatIf and -Confirm.

        Returns one PSBar.ActivityImportResult object with Path, Events,
        Imported, SkippedNoKeyword, SkippedExisting, SkippedOther, Failed and
        Activities (the activities that were added).

    .PARAMETER IcsPath
        Path of the .ics file.

    .PARAMETER TypeMapping
        Keyword to activity type, for example
        @{ 'feest' = 'Feest'; 'familiedag' = 'Familiedag' }. Every type must
        exist (New-PSBarActivityType).

    .EXAMPLE
        Import-PSBarActivity -IcsPath .\agenda.ics -TypeMapping @{ 'feest' = 'Feest'; 'familiedag' = 'Familiedag' }

        Imports the parties and family days of the exported calendar.

    .EXAMPLE
        Import-PSBarActivity -IcsPath .\agenda.ics -TypeMapping @{ 'feest' = 'Feest' } -WhatIf -WarningAction SilentlyContinue

        Shows which events would be imported, without the warnings for the
        events that are skipped.

    .NOTES
        Role:     Manager.
        Runs on:  The central host.
        Changes:  Adds Activity rows to the central database.

        A VTIMEZONE block is not read: the TZID is looked up by name, which
        works for the Windows names of Outlook and the common IANA names of
        Google. An unknown time zone is read as local time, with a warning.

    .LINK
        about_PSBar
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType('PSBar.ActivityImportResult')]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateScript({
                if (-not (Test-Path -LiteralPath $_ -PathType Leaf)) { throw "The file '$_' does not exist." }
                return $true
            })]
        [string]$IcsPath,

        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [hashtable]$TypeMapping
    )

    Assert-PSBarHostRole -HostRole Central -Reason 'The activity calendar is managed centrally.'
    Assert-PSBarPermission -Role Manager

    if ($TypeMapping.Count -eq 0) {
        throw 'The TypeMapping is empty. Give at least one keyword and type, for example @{ ''feest'' = ''Feest'' }.'
    }
    # Every type must exist before anything is imported; the longest keyword first.
    $keywords = foreach ($key in $TypeMapping.Keys) {
        $keyword = ([string]$key).Trim()
        if ([string]::IsNullOrEmpty($keyword)) { throw 'The TypeMapping contains an empty keyword.' }
        $typeName = [string]$TypeMapping[$key]
        $null = Resolve-PSBarActivityTypeId -Name $typeName
        [PSCustomObject]@{ Keyword = $keyword; Type = $typeName.Trim() }
    }
    $keywords = @($keywords | Sort-Object -Property @{ Expression = { $_.Keyword.Length }; Descending = $true }, Keyword)

    $fullPath = (Resolve-Path -LiteralPath $IcsPath -ErrorAction Stop).Path
    try {
        $content = [IO.File]::ReadAllText($fullPath)
    }
    catch {
        throw "Could not read '$fullPath': $($_.Exception.Message)"
    }
    $events = @(ConvertFrom-PSBarICalendar -Content $content)

    $counts = @{ Imported = 0; SkippedNoKeyword = 0; SkippedExisting = 0; SkippedOther = 0; Failed = 0 }
    $added  = New-Object -TypeName 'System.Collections.Generic.List[object]'

    foreach ($item in $events) {
        $summary = [string]$item.Summary
        $label   = "'$summary'"
        if ($null -ne $item.StartUtc) { $label += ' on ' + $item.StartUtc.ToString('yyyy-MM-dd HH:mm', [Globalization.CultureInfo]::InvariantCulture) + ' UTC' }

        if ($item.Cancelled) { Write-Warning "Skipped event $label`: it is cancelled."; $counts.SkippedOther++; continue }
        if ($item.Recurring) { Write-Warning "Skipped event $label`: it is a recurring event, and its occurrences are not expanded. Export them as separate events."; $counts.SkippedOther++; continue }
        if ($item.Problem -and (($null -eq $item.StartUtc) -or ($null -eq $item.EndUtc) -or ($item.Problem -like '*not after*'))) {
            Write-Warning "Skipped event $label`: $($item.Problem)."; $counts.SkippedOther++; continue
        }
        if ($item.Problem) { Write-Warning "Event $label`: $($item.Problem)." }

        $match = @($keywords | Where-Object { $summary.IndexOf($_.Keyword, [StringComparison]::OrdinalIgnoreCase) -ge 0 }) | Select-Object -First 1
        if ($null -eq $match) {
            Write-Warning "Skipped event $label`: no keyword of the TypeMapping in its name."
            $counts.SkippedNoKeyword++
            continue
        }

        $name = $summary
        if ($name.Length -gt 100) { $name = $name.Substring(0, 100) }
        if ($name.Length -lt 2) { Write-Warning "Skipped event $label`: the name is shorter than 2 characters."; $counts.SkippedOther++; continue }
        $startText = ConvertTo-PSBarUtcText -DateTime $item.StartUtc

        $location = $null
        if (-not [string]::IsNullOrWhiteSpace($item.Location)) {
            try {
                $null = Resolve-PSBarLocationId -Name $item.Location
                $location = $item.Location.Trim()
            }
            catch {
                Write-Warning "Skipped event $label`: its LOCATION '$($item.Location)' is not a PSBar location. Leave LOCATION empty for all locations."
                $counts.SkippedOther++
                continue
            }
        }

        $existing = [int](Invoke-PSBarQuery -As Scalar -SqlParameters @{ Name = $name; StartUtc = $startText } `
                -Query 'SELECT COUNT(*) FROM Activity WHERE Name = @Name COLLATE NOCASE AND StartUtc = @StartUtc;')
        if ($existing -gt 0) {
            Write-Warning "Skipped event $label`: an activity with the same name and start exists already."
            $counts.SkippedExisting++
            continue
        }

        $where = 'all locations'
        if ($location) { $where = $location }
        if (-not $PSCmdlet.ShouldProcess("$name ($startText, $where)", "Import activity of type $($match.Type)")) {
            continue
        }

        $notes = [string]$item.Description
        if ($notes.Length -gt 500) { $notes = $notes.Substring(0, 500) }
        $newParameters = @{
            Name        = $name
            Type        = $match.Type
            Start       = $item.StartUtc
            End         = $item.EndUtc
            Notes       = $notes
            Confirm     = $false
            WhatIf      = $false
            ErrorAction = 'Stop'
        }
        if ($location) { $newParameters.Location = $location }
        try {
            $activity = New-PSBarActivity @newParameters
            $added.Add($activity)
            $counts.Imported++
        }
        catch {
            Write-Error -Message "Could not import event $label`: $($_.Exception.Message)" -Category WriteError -TargetObject $summary
            $counts.Failed++
        }
    }

    Write-PSBarLog -Message ("Import-PSBarActivity '$fullPath': $($events.Count) event(s), $($counts.Imported) imported, " +
                             "$($counts.SkippedNoKeyword) without keyword, $($counts.SkippedExisting) existing, " +
                             "$($counts.SkippedOther) skipped otherwise, $($counts.Failed) failed.") -Level Info

    [PSCustomObject]@{
        PSTypeName       = 'PSBar.ActivityImportResult'
        Path             = $fullPath
        Events           = $events.Count
        Imported         = $counts.Imported
        SkippedNoKeyword = $counts.SkippedNoKeyword
        SkippedExisting  = $counts.SkippedExisting
        SkippedOther     = $counts.SkippedOther
        Failed           = $counts.Failed
        Activities       = $added.ToArray()
    }
}
