BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

    $centralData  = Join-Path -Path $TestDrive -ChildPath 'central'
    $endpointData = Join-Path -Path $TestDrive -ChildPath 'endpoint'
    $logPath      = Join-Path -Path $TestDrive -ChildPath 'logs'
    $cafeId       = [guid]::NewGuid().ToString()
    $afd1Id       = [guid]::NewGuid().ToString()

    # Switches this test session between "central host" and "endpoint" through
    # the configuration cache of the module (see Catalog.Tests.ps1).
    function Set-TestHost {
        param ([ValidateSet('Central', 'Endpoint')][string]$Role)

        if ($Role -eq 'Central') {
            $settings = @{ HostRole = 'Central'; LocationName = ''; LocationId = ''; DataPath = $centralData }
        }
        else {
            $settings = @{ HostRole = 'Endpoint'; LocationName = 'Cafetaria'; LocationId = $cafeId; DataPath = $endpointData }
        }
        $settings.LogPath = $logPath

        InModuleScope PSBar -Parameters $settings {
            $script:PSBarConfig = @{
                HostRole                  = $HostRole
                LocationName              = $LocationName
                LocationId                = $LocationId
                DataPath                  = $DataPath
                LogPath                   = $LogPath
                LogLevel                  = 'Error'
                EventLogSource            = 'PSBar'
                ThrottleLimit             = 5
                ClockSkewThresholdSeconds = 120
                Categories                = @('Bier', 'Wijn', 'Frisdrank', 'Water', 'Chips', 'Chocolade')
                Endpoints                 = @()
                Roles                     = @{
                    Teller  = @('BAR\PSBar-Tellers')
                    Manager = @('BAR\PSBar-Managers')
                    Admin   = @('BAR\PSBar-Admins')
                }
                Mail                      = @{ SmtpServer = 'smtp.bar.lab'; Port = 25; From = 'psbar@bar.lab' }
            }
        }
    }

    # A UTC moment as DateTime, so the tests do not depend on the time zone of
    # the computer that runs them.
    function New-UtcTime {
        param ([string]$Text)
        [DateTime]::SpecifyKind([datetime]::ParseExact($Text, 'yyyy-MM-dd HH:mm', [Globalization.CultureInfo]::InvariantCulture), [DateTimeKind]::Utc)
    }

    function Get-ImportCount {
        param ($Result, [string]$Type, [string]$Kind)
        ($Result | Where-Object { $_.Type -eq $Type }).$Kind
    }
}

AfterAll {
    InModuleScope PSBar { $script:PSBarConfig = $null }
    [GC]::Collect()
    [GC]::WaitForPendingFinalizers()
    [GC]::Collect()
}

Describe 'Activity calendar on the central host' -Tag 'Integration' {
    BeforeAll {
        Mock -ModuleName PSBar -CommandName Get-PSBarIdentityGroup -MockWith { 'BAR\PSBar-Managers' }
        Mock -ModuleName PSBar -CommandName Write-PSBarEventLogEntry -MockWith { }

        Set-TestHost -Role Central
        $null = Initialize-PSBarDatabase -Path (Join-Path -Path $centralData -ChildPath 'psbar.db')
        InModuleScope PSBar -Parameters @{ CafeId = $cafeId; Afd1Id = $afd1Id } {
            $insert = 'INSERT INTO Location (Id, Name, HostName, Active) VALUES (@Id, @Name, @HostName, 1);'
            $null = Invoke-PSBarQuery -As NonQuery -Query $insert -SqlParameters @{ Id = $CafeId; Name = 'Cafetaria'; HostName = 'PSBAR-CAFE' }
            $null = Invoke-PSBarQuery -As NonQuery -Query $insert -SqlParameters @{ Id = $Afd1Id; Name = 'Afdelingsbar'; HostName = 'PSBAR-AFD1' }
        }
    }

    BeforeEach {
        Set-TestHost -Role Central
    }

    Context 'activity types' {
        It 'creates a type with the default factor 1.5' {
            $type = New-PSBarActivityType -Name 'Feest'

            $type.PSObject.TypeNames | Should -Contain 'PSBar.ActivityType'
            $type.Name | Should -Be 'Feest'
            $type.DefaultFactor | Should -Be 1.5
            [guid]::Parse($type.Id) | Should -Not -BeNullOrEmpty
        }

        It 'creates a type with its own factor, also from the pipeline' {
            $created = @(
                [PSCustomObject]@{ Name = 'Sportdag'; DefaultFactor = '1.2' },
                [PSCustomObject]@{ Name = 'Examens'; DefaultFactor = '0.6' }
            ) | New-PSBarActivityType

            $created.Count | Should -Be 2
            (Get-PSBarActivityType -Name 'Examens').DefaultFactor | Should -Be 0.6
        }

        It 'refuses a name that exists already, without regard to case' {
            New-PSBarActivityType -Name 'FEEST' -ErrorVariable problems -ErrorAction SilentlyContinue

            # -ErrorVariable also collects the errors that PSSQLite writes inside
            # the call, so look for the message instead of counting all errors.
            @($problems | Where-Object { "$_" -like "*Could not create activity type 'FEEST'*exists already*" }).Count | Should -Be 1
            @(Get-PSBarActivityType -Name 'Feest').Count | Should -Be 1
        }

        It 'refuses a factor of 0 or less' {
            { New-PSBarActivityType -Name 'Niets' -DefaultFactor 0 } | Should -Throw
            { New-PSBarActivityType -Name 'Niets' -DefaultFactor -1 } | Should -Throw
        }

        It 'filters the types by name with wildcards and by Id' {
            $feest = Get-PSBarActivityType -Name 'Feest'

            (@(Get-PSBarActivityType -Name 'S*').Name -join ',') | Should -Be 'Sportdag'
            (Get-PSBarActivityType -Id $feest.Id).Name | Should -Be 'Feest'
            @(Get-PSBarActivityType).Count | Should -Be 3
        }
    }

    Context 'activities' {
        It 'adds an activity for one location, stored in UTC' {
            $activity = New-PSBarActivity -Name 'Kerstfeest' -Type 'feest' -Start (New-UtcTime '2026-12-20 13:00') -End (New-UtcTime '2026-12-20 17:00') -Location 'cafetaria' -Notes 'Met muziek'

            $activity.PSObject.TypeNames | Should -Contain 'PSBar.Activity'
            $activity.Type | Should -Be 'Feest'
            $activity.StartUtc | Should -Be '2026-12-20T13:00:00Z'
            $activity.EndUtc | Should -Be '2026-12-20T17:00:00Z'
            $activity.Location | Should -Be 'Cafetaria'
            $activity.LocationId | Should -Be $cafeId
            $activity.AllLocations | Should -BeFalse
            $activity.Notes | Should -Be 'Met muziek'
        }

        It 'adds an activity for all locations when -Location is omitted' {
            $activity = New-PSBarActivity -Name 'Nieuwjaarsreceptie' -Type 'Feest' -Start (New-UtcTime '2027-01-05 15:00') -End (New-UtcTime '2027-01-05 18:00')

            $activity.AllLocations | Should -BeTrue
            $activity.Location | Should -BeNullOrEmpty
            $activity.LocationId | Should -BeNullOrEmpty
        }

        It 'reads a time without a time zone from a CSV file as local time' {
            $csv = Join-Path -Path $TestDrive -ChildPath 'activiteiten.csv'
            @(
                'Name;Type;Start;End;Location;Notes'
                'Sportdag lente;Sportdag;2027-03-15 09:00;2027-03-15 16:00;Afdelingsbar;'
                'Examenperiode;Examens;2027-01-10;2027-01-24;;Iedereen studeert'
            ) | Set-Content -Path $csv -Encoding UTF8

            $added = @(Import-Csv -Path $csv -Delimiter ';' | New-PSBarActivity)

            $added.Count | Should -Be 2
            $expectedStart = ([datetime]'2027-03-15 09:00').ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture)
            $added[0].StartUtc | Should -Be $expectedStart
            $added[0].Location | Should -Be 'Afdelingsbar'
            $added[1].AllLocations | Should -BeTrue
            $added[1].Notes | Should -Be 'Iedereen studeert'
        }

        It 'refuses an end before or equal to the start, and an unknown type or location, per row' {
            $rows = @(
                [PSCustomObject]@{ Name = 'Verkeerd om'; Type = 'Feest'; Start = (New-UtcTime '2027-02-01 18:00'); End = (New-UtcTime '2027-02-01 14:00') },
                [PSCustomObject]@{ Name = 'Onbekend type'; Type = 'Concert'; Start = (New-UtcTime '2027-02-02 14:00'); End = (New-UtcTime '2027-02-02 18:00') },
                [PSCustomObject]@{ Name = 'Onbekende plaats'; Type = 'Feest'; Start = (New-UtcTime '2027-02-03 14:00'); End = (New-UtcTime '2027-02-03 18:00'); Location = 'Kelder' },
                [PSCustomObject]@{ Name = 'Goed'; Type = 'Feest'; Start = (New-UtcTime '2027-02-04 14:00'); End = (New-UtcTime '2027-02-04 18:00') }
            )

            $added = @($rows | New-PSBarActivity -ErrorVariable problems -ErrorAction SilentlyContinue)

            $added.Count | Should -Be 1
            $added[0].Name | Should -Be 'Goed'
            @($problems | Where-Object { "$_" -like "*Activity 'Verkeerd om'*must be after the start*" }).Count | Should -Be 1
            @($problems | Where-Object { "$_" -like "*Could not add activity 'Onbekend type'*Activity type 'Concert' does not exist*New-PSBarActivityType*" }).Count | Should -Be 1
            @($problems | Where-Object { "$_" -like "*Could not add activity 'Onbekende plaats'*Location 'Kelder' does not exist*" }).Count | Should -Be 1
        }

        It 'adds nothing under -WhatIf' {
            $before = @(Get-PSBarActivity).Count
            $null = New-PSBarActivity -Name 'Proef' -Type 'Feest' -Start (New-UtcTime '2027-04-01 10:00') -End (New-UtcTime '2027-04-01 11:00') -WhatIf

            @(Get-PSBarActivity).Count | Should -Be $before
        }
    }

    Context 'filters of Get-PSBarActivity' {
        It 'returns the activities in order of their start' {
            $all = @(Get-PSBarActivity)

            $all.Count | Should -Be 5
            ($all.StartUtc -join ',') | Should -Be ((@($all.StartUtc) | Sort-Object) -join ',')
        }

        It 'returns the activities that overlap -From and -To' {
            $found = @(Get-PSBarActivity -From (New-UtcTime '2027-01-01 00:00') -To (New-UtcTime '2027-01-11 00:00'))

            # The reception on 5 January and the exam period that starts on 10 January.
            (@($found.Name) -join ',') | Should -Be 'Nieuwjaarsreceptie,Examenperiode'
        }

        It 'returns the activities of a location together with those for all locations' {
            $found = @(Get-PSBarActivity -Location 'Afd*')

            $found.Name | Should -Contain 'Sportdag lente'
            $found.Name | Should -Contain 'Nieuwjaarsreceptie'
            $found.Name | Should -Not -Contain 'Kerstfeest'
        }

        It 'filters by type and by Id' {
            @(Get-PSBarActivity -Type 'Feest').Count | Should -Be 3
            $one = @(Get-PSBarActivity -Type 'Sportdag')[0]
            (Get-PSBarActivity -Id $one.Id).Name | Should -Be 'Sportdag lente'
        }
    }

    Context 'Remove-PSBarActivity' {
        It 'removes nothing under -WhatIf' {
            $goed = @(Get-PSBarActivity | Where-Object Name -eq 'Goed')[0]
            Remove-PSBarActivity -Id $goed.Id -WhatIf

            Get-PSBarActivity -Id $goed.Id | Should -Not -BeNullOrEmpty
        }

        It 'removes an activity from the pipeline' {
            Get-PSBarActivity | Where-Object Name -eq 'Goed' | Remove-PSBarActivity -Confirm:$false

            @(Get-PSBarActivity | Where-Object Name -eq 'Goed').Count | Should -Be 0
        }

        It 'gives an error for an activity that does not exist' {
            Remove-PSBarActivity -Id ([guid]::NewGuid()) -Confirm:$false -ErrorVariable problems -ErrorAction SilentlyContinue

            @($problems | Where-Object { "$_" -like 'Activity * does not exist.' }).Count | Should -Be 1
        }
    }

    Context 'the rules in the schema' {
        It 'refuses an activity that ends before it starts, a factor of 0 and a second factor for the same type and category' {
            InModuleScope PSBar {
                $typeId = (Get-PSBarActivityType -Name 'Feest').Id
                {
                    Invoke-PSBarQuery -As NonQuery -Query @'
INSERT INTO Activity (Id, ActivityTypeId, LocationId, Name, StartUtc, EndUtc) VALUES (@Id, @TypeId, NULL, 'x', '2027-01-02T10:00:00Z', '2027-01-02T09:00:00Z');
'@ -SqlParameters @{ Id = [guid]::NewGuid().ToString(); TypeId = $typeId }
                } | Should -Throw -ExpectedMessage '*CHECK*'
                {
                    Invoke-PSBarQuery -As NonQuery -Query "INSERT INTO ActivityType (Id, Name, DefaultFactor) VALUES (@Id, 'Nul', 0);" -SqlParameters @{ Id = [guid]::NewGuid().ToString() }
                } | Should -Throw -ExpectedMessage '*CHECK*'

                $insertFactor = "INSERT INTO ActivityFactor (ActivityTypeId, Category, Factor, SampleCount, UpdatedUtc) VALUES (@TypeId, 'Bier', @Factor, 1, '2026-12-10T10:00:00Z');"
                $null = Invoke-PSBarQuery -As NonQuery -Query $insertFactor -SqlParameters @{ TypeId = $typeId; Factor = 1.8 }
                { Invoke-PSBarQuery -As NonQuery -Query $insertFactor -SqlParameters @{ TypeId = $typeId; Factor = 1.9 } } |
                    Should -Throw -ExpectedMessage '*UNIQUE*'
                { Invoke-PSBarQuery -As NonQuery -Query "UPDATE ActivityFactor SET Factor = 0 WHERE ActivityTypeId = @TypeId;" -SqlParameters @{ TypeId = $typeId } } |
                    Should -Throw -ExpectedMessage '*CHECK*'
            }
        }
    }

    Context 'activities in the catalog of an endpoint' {
        BeforeAll {
            # The central database of the contexts above has two locations,
            # three types and four activities: two for all locations, one for the
            # cafetaria and one for the afdelingsbar.
            Set-TestHost -Role Central
            $catalog = Get-PSBarCatalog -LocationId $cafeId

            Set-TestHost -Role Endpoint
            $null = Initialize-PSBarDatabase -Path (Join-Path -Path $endpointData -ChildPath 'psbar.db')
        }

        It 'sends every type, and only the activities of the location and those for all locations' {
            @($catalog.ActivityTypes).Count | Should -Be 3
            $names = @($catalog.Activities | ForEach-Object { $_.Name })
            $names | Should -Contain 'Kerstfeest'
            $names | Should -Contain 'Nieuwjaarsreceptie'
            $names | Should -Contain 'Examenperiode'
            $names | Should -Not -Contain 'Sportdag lente'
        }

        It 'imports the types and activities on the endpoint, after the location they refer to' {
            Set-TestHost -Role Endpoint
            $result = @(Import-PSBarCatalog -Catalog $catalog)

            Get-ImportCount -Result $result -Type ActivityType -Kind Inserted | Should -Be 3
            Get-ImportCount -Result $result -Type Activity -Kind Inserted | Should -Be 3
            InModuleScope PSBar {
                [int](Invoke-PSBarQuery -As Scalar -Query 'SELECT COUNT(*) FROM Activity;') | Should -Be 3
                [int](Invoke-PSBarQuery -As Scalar -Query 'SELECT COUNT(*) FROM Activity WHERE LocationId IS NULL;') | Should -Be 2
            }
        }

        It 'changes nothing when the same catalog comes again' {
            Set-TestHost -Role Endpoint
            $result = @(Import-PSBarCatalog -Catalog $catalog)

            Get-ImportCount -Result $result -Type Activity -Kind Unchanged | Should -Be 3
            Get-ImportCount -Result $result -Type Activity -Kind Removed | Should -Be 0
        }

        It 'survives the serialization of remoting' {
            Set-TestHost -Role Endpoint
            $remote = [System.Management.Automation.PSSerializer]::Deserialize([System.Management.Automation.PSSerializer]::Serialize($catalog, 5))
            $result = @(Import-PSBarCatalog -Catalog $remote)

            Get-ImportCount -Result $result -Type Activity -Kind Unchanged | Should -Be 3
        }

        It 'removes on the endpoint an activity that was removed on the central host' {
            Set-TestHost -Role Central
            Get-PSBarActivity | Where-Object Name -eq 'Kerstfeest' | Remove-PSBarActivity -Confirm:$false
            $newCatalog = Get-PSBarCatalog -LocationId $cafeId

            Set-TestHost -Role Endpoint
            $result = @(Import-PSBarCatalog -Catalog $newCatalog)

            Get-ImportCount -Result $result -Type Activity -Kind Removed | Should -Be 1
            InModuleScope PSBar {
                [int](Invoke-PSBarQuery -As Scalar -Query "SELECT COUNT(*) FROM Activity WHERE Name = 'Kerstfeest';") | Should -Be 0
            }
        }

        It 'imports a catalog of an older central host without activities, and keeps the activities' {
            Set-TestHost -Role Endpoint
            $old = [PSCustomObject]@{
                LocationId = $catalog.LocationId; GeneratedUtc = $catalog.GeneratedUtc
                Location = $catalog.Location; Suppliers = $catalog.Suppliers; Products = $catalog.Products
            }

            $result = @(Import-PSBarCatalog -Catalog $old)

            @($result | Where-Object { $_.Type -in 'ActivityType', 'Activity' }).Count | Should -Be 0
            InModuleScope PSBar {
                [int](Invoke-PSBarQuery -As Scalar -Query 'SELECT COUNT(*) FROM Activity;') | Should -Be 2
            }
        }
    }
}
