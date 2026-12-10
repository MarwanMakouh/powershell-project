BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

    # A small calendar as Google Calendar exports it, with CRLF line ends:
    #   1. a party in Brussels time, whose SUMMARY is folded over two lines
    #   2. an all-day family day (VALUE=DATE), for all locations
    #   3. a staff meeting without a keyword of the mapping
    #   4. a party in UTC with an alarm that has its own DESCRIPTION, and
    #      escaped commas in its SUMMARY
    $icsLines = @(
        'BEGIN:VCALENDAR'
        'VERSION:2.0'
        'PRODID:-//Google Inc//Google Calendar 70.9054//EN'
        'BEGIN:VEVENT'
        'UID:feest-1@google.com'
        'DTSTART;TZID=Europe/Brussels:20261220T140000'
        'DTEND;TZID=Europe/Brussels:20261220T180000'
        'SUMMARY:Groot kerstfeest in de cafe'
        ' taria met muziek'
        'LOCATION:Cafetaria'
        'DESCRIPTION:Met een DJ\, en hapjes.'
        'END:VEVENT'
        'BEGIN:VEVENT'
        'UID:familie-1@google.com'
        'DTSTART;VALUE=DATE:20270105'
        'DTEND;VALUE=DATE:20270106'
        'SUMMARY:Familiedag'
        'END:VEVENT'
        'BEGIN:VEVENT'
        'UID:vergadering-1@google.com'
        'DTSTART:20270107T090000Z'
        'DTEND:20270107T100000Z'
        'SUMMARY:Personeelsvergadering'
        'END:VEVENT'
        'BEGIN:VEVENT'
        'UID:feest-2@google.com'
        'DTSTART:20270210T150000Z'
        'DURATION:PT3H'
        'SUMMARY:Carnavalfeest\, met optocht'
        'BEGIN:VALARM'
        'ACTION:DISPLAY'
        'DESCRIPTION:Herinnering'
        'TRIGGER:-PT30M'
        'END:VALARM'
        'END:VEVENT'
        'END:VCALENDAR'
    )
    $icsText = $icsLines -join "`r`n"

    $mapping = @{ 'feest' = 'Feest'; 'familiedag' = 'Familiedag' }
}

Describe 'ConvertFrom-PSBarICalendar' {
    BeforeAll {
        $events = InModuleScope PSBar -Parameters @{ Text = $icsText } { @(ConvertFrom-PSBarICalendar -Content $Text) }
    }

    It 'reads every VEVENT' {
        $events.Count | Should -Be 4
    }

    It 'joins a folded line: the leading space of the next line is removed' {
        $events[0].Summary | Should -BeExactly 'Groot kerstfeest in de cafetaria met muziek'
    }

    It 'converts a time with TZID Europe/Brussels to UTC' {
        # December: Brussels is UTC+1.
        $events[0].StartUtc.ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture) | Should -Be '2026-12-20T13:00:00Z'
        $events[0].EndUtc.ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture) | Should -Be '2026-12-20T17:00:00Z'
        $events[0].StartUtc.Kind | Should -Be 'Utc'
        $events[0].Problem | Should -BeNullOrEmpty
    }

    It 'unescapes text values and reads LOCATION' {
        $events[0].Description | Should -BeExactly 'Met een DJ, en hapjes.'
        $events[0].Location | Should -Be 'Cafetaria'
        $events[3].Summary | Should -BeExactly 'Carnavalfeest, met optocht'
    }

    It 'reads an all-day event from local midnight to the next local midnight' {
        $expectedStart = [DateTime]::SpecifyKind([datetime]'2027-01-05', [DateTimeKind]::Local).ToUniversalTime()

        $events[1].AllDay | Should -BeTrue
        $events[1].StartUtc | Should -Be $expectedStart
        ($events[1].EndUtc - $events[1].StartUtc).TotalHours | Should -Be 24
        $events[1].Location | Should -BeNullOrEmpty
    }

    It 'reads a time in UTC, and uses DURATION when there is no DTEND' {
        $events[3].StartUtc.ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture) | Should -Be '2027-02-10T15:00:00Z'
        ($events[3].EndUtc - $events[3].StartUtc).TotalHours | Should -Be 3
    }

    It 'ignores the properties of a VALARM inside the event' {
        $events[3].Description | Should -BeNullOrEmpty
    }

    It 'marks a recurring, a cancelled and an incomplete event' {
        $text = @(
            'BEGIN:VCALENDAR'
            'BEGIN:VEVENT', 'SUMMARY:Wekelijks feest', 'DTSTART:20270101T100000Z', 'DTEND:20270101T110000Z', 'RRULE:FREQ=WEEKLY', 'END:VEVENT'
            'BEGIN:VEVENT', 'SUMMARY:Afgelast feest', 'DTSTART:20270102T100000Z', 'DTEND:20270102T110000Z', 'STATUS:CANCELLED', 'END:VEVENT'
            'BEGIN:VEVENT', 'SUMMARY:Feest zonder einde', 'DTSTART:20270103T100000Z', 'END:VEVENT'
            'BEGIN:VEVENT', 'SUMMARY:Feest in Narnia', 'DTSTART;TZID=Narnia/Cair_Paravel:20270104T100000', 'DTEND;TZID=Narnia/Cair_Paravel:20270104T110000', 'END:VEVENT'
            'END:VCALENDAR'
        ) -join "`n"
        $marked = InModuleScope PSBar -Parameters @{ Text = $text } { @(ConvertFrom-PSBarICalendar -Content $Text) }

        $marked[0].Recurring | Should -BeTrue
        $marked[1].Cancelled | Should -BeTrue
        $marked[2].Problem | Should -BeLike '*no DTEND or DURATION*'
        $marked[3].Problem | Should -BeLike "*unknown time zone 'Narnia/Cair_Paravel'*"
        $marked[3].StartUtc | Should -Not -BeNullOrEmpty
    }
}

Describe 'Import-PSBarActivity' {
    BeforeEach {
        $icsPath = Join-Path -Path $TestDrive -ChildPath 'agenda.ics'
        [IO.File]::WriteAllText($icsPath, $icsText)

        Mock -ModuleName PSBar -CommandName Assert-PSBarHostRole -MockWith { }
        Mock -ModuleName PSBar -CommandName Assert-PSBarPermission -MockWith { }
        Mock -ModuleName PSBar -CommandName Write-PSBarLog -MockWith { }
        Mock -ModuleName PSBar -CommandName Resolve-PSBarActivityTypeId -MockWith {
            if (@('Feest', 'Familiedag') -notcontains $Name) { throw "Activity type '$Name' does not exist." }
            "id-$Name"
        }
        Mock -ModuleName PSBar -CommandName Resolve-PSBarLocationId -MockWith {
            if ($Name -ne 'Cafetaria') { throw "Location '$Name' does not exist." }
            'id-cafetaria'
        }
        # No existing activities, unless a test says otherwise.
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -MockWith { 0 }
        Mock -ModuleName PSBar -CommandName New-PSBarActivity -MockWith {
            [PSCustomObject]@{ PSTypeName = 'PSBar.Activity'; Name = $Name; Type = $Type; Location = $Location }
        }
    }

    It 'imports the events with a keyword and returns a summary' {
        $result = Import-PSBarActivity -IcsPath $icsPath -TypeMapping $mapping -WarningAction SilentlyContinue

        $result.PSObject.TypeNames | Should -Contain 'PSBar.ActivityImportResult'
        $result.Events | Should -Be 4
        $result.Imported | Should -Be 3
        $result.SkippedNoKeyword | Should -Be 1
        $result.SkippedExisting | Should -Be 0
        @($result.Activities).Count | Should -Be 3
    }

    It 'gives the type of the keyword, the location of LOCATION, and the folded name in one piece' {
        $null = Import-PSBarActivity -IcsPath $icsPath -TypeMapping $mapping -WarningAction SilentlyContinue

        Should -Invoke -ModuleName PSBar -CommandName New-PSBarActivity -Times 1 -Exactly -ParameterFilter {
            ($Name -eq 'Groot kerstfeest in de cafetaria met muziek') -and ($Type -eq 'Feest') -and ($Location -eq 'Cafetaria') -and
            ($Start.ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture) -eq '2026-12-20T13:00:00Z') -and
            ($Notes -eq 'Met een DJ, en hapjes.')
        }
    }

    It 'imports an all-day event for all locations, and the longest keyword wins' {
        $null = Import-PSBarActivity -IcsPath $icsPath -TypeMapping @{ 'feest' = 'Feest'; 'familiedag' = 'Familiedag'; 'dag' = 'Feest' } -WarningAction SilentlyContinue

        Should -Invoke -ModuleName PSBar -CommandName New-PSBarActivity -Times 1 -Exactly -ParameterFilter {
            ($Name -eq 'Familiedag') -and ($Type -eq 'Familiedag') -and ([string]::IsNullOrEmpty($Location)) -and
            (($End - $Start).TotalHours -eq 24)
        }
    }

    It 'skips an event without a keyword, with a warning that names it' {
        $null = Import-PSBarActivity -IcsPath $icsPath -TypeMapping $mapping -WarningVariable warnings -WarningAction SilentlyContinue

        @($warnings | Where-Object { "$_" -like "*'Personeelsvergadering'*no keyword*" }).Count | Should -Be 1
        Should -Invoke -ModuleName PSBar -CommandName New-PSBarActivity -Times 0 -Exactly -ParameterFilter { $Name -eq 'Personeelsvergadering' }
    }

    It 'skips an event that exists already (same name and start), with a warning' {
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $SqlParameters.Name -eq 'Familiedag' } -MockWith { 1 }

        $result = Import-PSBarActivity -IcsPath $icsPath -TypeMapping $mapping -WarningVariable warnings -WarningAction SilentlyContinue

        $result.SkippedExisting | Should -Be 1
        $result.Imported | Should -Be 2
        @($warnings | Where-Object { "$_" -like "*'Familiedag'*exists already*" }).Count | Should -Be 1
    }

    It 'skips an event whose LOCATION is not a PSBar location' {
        $other = $icsText.Replace('LOCATION:Cafetaria', 'LOCATION:Feestzaal')
        [IO.File]::WriteAllText($icsPath, $other)

        $result = Import-PSBarActivity -IcsPath $icsPath -TypeMapping $mapping -WarningVariable warnings -WarningAction SilentlyContinue

        $result.SkippedOther | Should -Be 1
        @($warnings | Where-Object { "$_" -like "*LOCATION 'Feestzaal' is not a PSBar location*" }).Count | Should -Be 1
    }

    It 'imports nothing under -WhatIf' {
        $result = Import-PSBarActivity -IcsPath $icsPath -TypeMapping $mapping -WhatIf -WarningAction SilentlyContinue

        $result.Imported | Should -Be 0
        Should -Invoke -ModuleName PSBar -CommandName New-PSBarActivity -Times 0 -Exactly
    }

    It 'stops before importing anything when a type of the mapping does not exist' {
        { Import-PSBarActivity -IcsPath $icsPath -TypeMapping @{ 'concert' = 'Concert' } } | Should -Throw -ExpectedMessage "*Activity type 'Concert' does not exist*"
        Should -Invoke -ModuleName PSBar -CommandName New-PSBarActivity -Times 0 -Exactly
    }

    It 'refuses a file that does not exist' {
        { Import-PSBarActivity -IcsPath (Join-Path -Path $TestDrive -ChildPath 'nope.ics') -TypeMapping $mapping } | Should -Throw -ExpectedMessage '*does not exist*'
    }

    It 'counts a failing activity and goes on with the next one' {
        Mock -ModuleName PSBar -CommandName New-PSBarActivity -ParameterFilter { $Name -eq 'Familiedag' } -MockWith { throw 'disk full' }

        $result = Import-PSBarActivity -IcsPath $icsPath -TypeMapping $mapping -ErrorVariable problems -ErrorAction SilentlyContinue -WarningAction SilentlyContinue

        $result.Failed | Should -Be 1
        $result.Imported | Should -Be 2
        # -ErrorVariable also holds the error of the mock itself: look for the message.
        @($problems | Where-Object { "$_" -like "*Could not import event 'Familiedag'*disk full*" }).Count | Should -Be 1
    }
}
