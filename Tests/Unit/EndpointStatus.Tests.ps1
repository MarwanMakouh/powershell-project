BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

    # What a healthy host reports: the version and schema of this module.
    $moduleVersion = (Import-PowerShellDataFile -Path (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1')).ModuleVersion
    $schemaVersion = (Get-ChildItem -Path (Join-Path -Path $repoRoot -ChildPath 'PSBar\Data\schema') -Filter '*.sql' |
                      ForEach-Object { [int]($_.Name -split '_')[0] } | Measure-Object -Maximum).Maximum
    $locationId = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'

    # The answer of the remote check for one host; -Change overrides fields.
    function New-EndpointAnswer {
        param ([string]$ComputerName, [hashtable]$Change = @{})
        $answer = @{
            PSComputerName    = $ComputerName
            InstalledVersion  = $moduleVersion
            HostRole          = 'Endpoint'
            LocationId        = $locationId
            DatabaseExists    = $true
            SchemaVersion     = $schemaVersion
            EventSourceExists = $true
            Error             = ''
            # A registered Maintenance task that ran fine, and a backup of last night.
            TaskState         = 'Ready'
            LastTaskRunUtc    = [DateTime]::UtcNow.AddHours(-5).ToString('yyyy-MM-ddTHH:mm:ssZ')
            LastTaskResult    = 0
            LastBackupUtc     = [DateTime]::UtcNow.AddHours(-5).ToString('yyyy-MM-ddTHH:mm:ssZ')
            HostStatusError   = ''
            UtcNow            = [DateTime]::UtcNow.ToString('o')
        }
        foreach ($key in $Change.Keys) { $answer[$key] = $Change[$key] }
        [PSCustomObject]$answer
    }

    # A time N hours ago, stored the way SyncLog stores it.
    function Get-UtcText {
        param ([double]$HoursAgo)
        [DateTime]::UtcNow.AddHours(-$HoursAgo).ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture)
    }
}

Describe 'Test-PSBarEndpoint' {
    BeforeEach {
        Mock -ModuleName PSBar -CommandName Assert-PSBarHostRole -MockWith { }
        Mock -ModuleName PSBar -CommandName Assert-PSBarPermission -MockWith { }
        Mock -ModuleName PSBar -CommandName Write-PSBarLog -MockWith { }
        Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith {
            @{
                HostRole                  = 'Central'
                ThrottleLimit             = 5
                ClockSkewThresholdSeconds = 120
                StaleSyncHours            = 26
                Endpoints                 = @(
                    @{ HostName = 'PSBAR-CAFE'; LocationName = 'Cafetaria' }
                    @{ HostName = 'PSBAR-AFD1'; LocationName = 'Afdelingsbar' }
                )
            }
        }
        # The central database. Pester 6 does not fall back to the real
        # command, so every query has its own mock; any other query fails.
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -MockWith { throw "Unexpected query: $Query" }
        # The Location row of every host.
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -like '*FROM Location*' } -MockWith {
            [PSCustomObject]@{ Id = $locationId; Name = 'Cafetaria' }
        }
        # The last successful sync: two hours ago.
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -like '*NothingToSync*' } -MockWith {
            Get-UtcText -HoursAgo 2
        }
        # The newest SyncLog row: that same sync, nothing rejected.
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -like '*RowsRejected FROM SyncLog*' } -MockWith {
            [PSCustomObject]@{ StartedUtc = (Get-UtcText -HoursAgo 2); Status = 'Synced'; RowsRejected = 0 }
        }
        # One synchronized count, and a stock computed from it.
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -like '*FROM StockCount WHERE*' } -MockWith { 1 }
        Mock -ModuleName PSBar -CommandName Get-PSBarStock -MockWith {
            [PSCustomObject]@{ Location = 'Cafetaria'; Product = 'Cola'; CurrentStock = 24 }
        }
        # Every host answers as a healthy host, unless a test says otherwise.
        Mock -ModuleName PSBar -CommandName Invoke-Command -MockWith {
            foreach ($computer in $ComputerName) { New-EndpointAnswer -ComputerName $computer }
        }
        # Version 1.2.0: the drift check. Every host is in its desired state.
        Mock -ModuleName PSBar -CommandName Get-PSBarDrift -MockWith {
            foreach ($computer in $HostName) {
                [PSCustomObject]@{ PSTypeName = 'PSBar.Drift'; HostName = $computer; Reachable = $true; InDesiredState = $true; Resource = $null; Severity = $null; Expected = $null; Actual = $null; Message = '' }
            }
        }
    }

    It 'refuses without the Manager role' {
        Mock -ModuleName PSBar -CommandName Assert-PSBarPermission -MockWith { throw 'Access denied: this action needs the role Manager.' }

        { Test-PSBarEndpoint } | Should -Throw -ExpectedMessage '*Manager*'
        Should -Invoke -ModuleName PSBar -CommandName Invoke-Command -Times 0 -Exactly
    }

    It 'checks every endpoint of the configuration in one parallel call' {
        $results = @(Test-PSBarEndpoint)

        $results.Count | Should -Be 2
        $results[0].HostName | Should -Be 'PSBAR-CAFE'
        $results[1].HostName | Should -Be 'PSBAR-AFD1'
        Should -Invoke -ModuleName PSBar -CommandName Invoke-Command -Times 1 -Exactly -ParameterFilter {
            (@($ComputerName).Count -eq 2) -and ($ThrottleLimit -eq 5)
        }
    }

    It 'reports a healthy host as Healthy without Issues' {
        $result = Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE'

        $result.PSObject.TypeNames | Should -Contain 'PSBar.EndpointStatus'
        $result.Reachable | Should -BeTrue
        $result.Status | Should -Be 'Healthy'
        @($result.Issues).Count | Should -Be 0
        $result.InstalledVersion | Should -Be $moduleVersion
        $result.ExpectedVersion | Should -Be $moduleVersion
        $result.SchemaVersion | Should -Be $schemaVersion
        [math]::Abs($result.ClockSkewSeconds) | Should -BeLessThan 5
        $result.LastSyncUtc | Should -Match '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$'
    }

    It 'reports an unreachable host with Reachable false and status Unreachable, and checks the other' {
        Mock -ModuleName PSBar -CommandName Invoke-Command -MockWith {
            New-EndpointAnswer -ComputerName 'PSBAR-CAFE'
            # -ErrorAction Continue: as a real Invoke-Command, a non-terminating error.
            Write-Error -Message '[PSBAR-AFD1] Connecting to remote server PSBAR-AFD1 failed: The WinRM client cannot complete the operation.' `
                        -TargetObject 'PSBAR-AFD1' -ErrorAction Continue
        }

        $results = @(Test-PSBarEndpoint)

        $results[0].Status | Should -Be 'Healthy'
        $results[1].Reachable | Should -BeFalse
        $results[1].Status | Should -Be 'Unreachable'
        $results[1].Issues | Should -BeLike 'Unreachable:*'
        $results[1].InstalledVersion | Should -BeNullOrEmpty
    }

    It 'gives Warning for a version that differs from the central host' {
        Mock -ModuleName PSBar -CommandName Invoke-Command -MockWith {
            New-EndpointAnswer -ComputerName 'PSBAR-CAFE' -Change @{ InstalledVersion = '0.0.1' }
        }

        $result = Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE'

        $result.Status | Should -Be 'Warning'
        $result.InstalledVersion | Should -Be '0.0.1'
        $result.Issues | Should -BeLike "PSBar: version 0.0.1 is installed, the central host has $moduleVersion*"
    }

    It 'gives Warning for a clock difference above the threshold' {
        Mock -ModuleName PSBar -CommandName Invoke-Command -MockWith {
            New-EndpointAnswer -ComputerName 'PSBAR-CAFE' -Change @{ UtcNow = [DateTime]::UtcNow.AddSeconds(300).ToString('o') }
        }

        $result = Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE'

        $result.Status | Should -Be 'Warning'
        $result.ClockSkewSeconds | Should -BeGreaterThan 120
        $result.Issues | Should -BeLike 'Clock:*threshold 120 s*'
    }

    It 'accepts a clock difference below the threshold, also when the host is behind' {
        Mock -ModuleName PSBar -CommandName Invoke-Command -MockWith {
            New-EndpointAnswer -ComputerName 'PSBAR-CAFE' -Change @{ UtcNow = [DateTime]::UtcNow.AddSeconds(-60).ToString('o') }
        }

        $result = Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE'

        $result.Status | Should -Be 'Healthy'
        $result.ClockSkewSeconds | Should -BeLessThan 0
    }

    It 'gives Warning when PSBar is not installed' {
        Mock -ModuleName PSBar -CommandName Invoke-Command -MockWith {
            New-EndpointAnswer -ComputerName 'PSBAR-CAFE' -Change @{ InstalledVersion = $null; HostRole = $null; LocationId = $null; DatabaseExists = $false; SchemaVersion = $null }
        }

        $result = Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE'

        $result.Status | Should -Be 'Warning'
        $result.Issues | Should -BeLike 'PSBar: not installed*'
    }

    It 'gives Warning for a LocationId that differs from the central database' {
        Mock -ModuleName PSBar -CommandName Invoke-Command -MockWith {
            New-EndpointAnswer -ComputerName 'PSBAR-CAFE' -Change @{ LocationId = '00000000-1111-2222-3333-444444444444' }
        }

        $result = Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE'

        $result.Status | Should -Be 'Warning'
        $result.Issues | Should -BeLike "Configuration: LocationId*$locationId*"
    }

    It 'gives Warning for a missing database and a missing event source' {
        Mock -ModuleName PSBar -CommandName Invoke-Command -MockWith {
            New-EndpointAnswer -ComputerName 'PSBAR-CAFE' -Change @{ DatabaseExists = $false; SchemaVersion = $null; EventSourceExists = $false }
        }

        $result = Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE'

        $result.Status | Should -Be 'Warning'
        @($result.Issues).Count | Should -Be 2
        @($result.Issues | Where-Object { $_ -like 'Database:*' }).Count | Should -Be 1
        @($result.Issues | Where-Object { $_ -like 'Event log:*' }).Count | Should -Be 1
    }

    Context 'Sync status and stock, from the central database' {
        It 'gives Warning when the host was never synchronized' {
            Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -like '*NothingToSync*' } -MockWith { $null }
            Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -like '*RowsRejected FROM SyncLog*' } -MockWith { }

            $result = Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE'

            $result.Status | Should -Be 'Warning'
            $result.LastSyncUtc | Should -BeNullOrEmpty
            $result.Issues | Should -BeLike 'Sync:*never synchronized*'
        }

        It 'gives Warning when the last successful sync is older than StaleSyncHours' {
            Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -like '*NothingToSync*' } -MockWith {
                Get-UtcText -HoursAgo 30
            }

            $result = Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE'

            $result.Status | Should -Be 'Warning'
            $result.LastSyncUtc | Should -Not -BeNullOrEmpty
            $result.Issues | Should -BeLike 'Sync:*more than StaleSyncHours (26 h)*'
        }

        It 'accepts a last sync within StaleSyncHours, also when StaleSyncHours is raised' {
            Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith {
                @{ HostRole = 'Central'; ThrottleLimit = 5; ClockSkewThresholdSeconds = 120; StaleSyncHours = 48
                   Endpoints = @(@{ HostName = 'PSBAR-CAFE'; LocationName = 'Cafetaria' }) }
            }
            Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -like '*NothingToSync*' } -MockWith {
                Get-UtcText -HoursAgo 30
            }

            $result = Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE'

            $result.Status | Should -Be 'Healthy'
        }

        It 'gives Warning when the newest SyncLog row rejected rows' {
            Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -like '*RowsRejected FROM SyncLog*' } -MockWith {
                [PSCustomObject]@{ StartedUtc = (Get-UtcText -HoursAgo 1); Status = 'PartiallySynced'; RowsRejected = 2 }
            }

            $result = Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE'

            $result.Status | Should -Be 'Warning'
            @($result.Issues).Count | Should -Be 1
            $result.Issues | Should -BeLike "Sync:*rejected 2 row(s)*Get-PSBarSyncLog -Location 'Cafetaria'*"
        }

        It 'reads only the newest SyncLog row of the location of the host' {
            $null = Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE'

            Should -Invoke -ModuleName PSBar -CommandName Invoke-PSBarQuery -Times 1 -Exactly -ParameterFilter {
                ($Query -like '*RowsRejected FROM SyncLog*') -and ($Query -like '*LIMIT 1*') -and ($SqlParameters.LocationId -eq $locationId)
            }
        }

        It 'checks Get-PSBarStock for the location of the host, with the name escaped for wildcards' {
            Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -like '*FROM Location*' } -MockWith {
                [PSCustomObject]@{ Id = $locationId; Name = 'Bar [1]' }
            }

            $null = Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE'

            Should -Invoke -ModuleName PSBar -CommandName Get-PSBarStock -Times 1 -Exactly -ParameterFilter {
                $Location -eq 'Bar `[1`]'
            }
        }

        It 'gives Warning when Get-PSBarStock fails on the central host' {
            Mock -ModuleName PSBar -CommandName Get-PSBarStock -MockWith { throw 'no such table: StockCountLine' }

            $result = Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE'

            $result.Status | Should -Be 'Warning'
            $result.Issues | Should -BeLike "Stock: Get-PSBarStock could not compute the stock of 'Cafetaria'*no such table*"
        }

        It 'gives Warning when counts arrived but Get-PSBarStock shows no stock' {
            Mock -ModuleName PSBar -CommandName Get-PSBarStock -MockWith {
                [PSCustomObject]@{ Location = 'Cafetaria'; Product = 'Cola'; CurrentStock = $null }
            }

            $result = Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE'

            $result.Status | Should -Be 'Warning'
            $result.Issues | Should -BeLike "Stock:*1 count(s) of 'Cafetaria'*no stock*"
        }

        It 'accepts an unknown stock when no count has arrived yet' {
            Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -like '*FROM StockCount WHERE*' } -MockWith { 0 }
            Mock -ModuleName PSBar -CommandName Get-PSBarStock -MockWith {
                [PSCustomObject]@{ Location = 'Cafetaria'; Product = 'Cola'; CurrentStock = $null }
            }

            $result = Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE'

            $result.Status | Should -Be 'Healthy'
        }

        It 'still shows LastSyncUtc and the sync issues of a host that cannot be reached' {
            Mock -ModuleName PSBar -CommandName Invoke-Command -MockWith {
                Write-Error -Message '[PSBAR-CAFE] Connecting to remote server PSBAR-CAFE failed.' -TargetObject 'PSBAR-CAFE' -ErrorAction Continue
            }
            Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -like '*NothingToSync*' } -MockWith {
                Get-UtcText -HoursAgo 30
            }

            $result = Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE' 2>$null

            $result.Status | Should -Be 'Unreachable'
            $result.LastSyncUtc | Should -Not -BeNullOrEmpty
            @($result.Issues).Count | Should -Be 2
            $result.Issues[0] | Should -BeLike 'Unreachable:*'
            $result.Issues[1] | Should -BeLike 'Sync:*StaleSyncHours*'
        }

        It 'skips the sync and stock checks of a host without a Location row' {
            Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -like '*FROM Location*' } -MockWith { }

            $result = Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE'

            $result.Status | Should -Be 'Warning'
            @($result.Issues).Count | Should -Be 1
            $result.Issues | Should -BeLike 'Configuration: the central database has no Location*'
            Should -Invoke -ModuleName PSBar -CommandName Get-PSBarStock -Times 0 -Exactly
        }
    }

    Context 'Scheduled task and backup of a bar location' {
        It 'shows the task state, the last run and the last backup' {
            $result = Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE'

            $result.HostRole | Should -Be 'Endpoint'
            $result.TaskState | Should -Be 'Ready'
            $result.LastTaskResult | Should -Be 0
            $result.LastBackupUtc | Should -Not -BeNullOrEmpty
            $result.Status | Should -Be 'Healthy'
        }

        It 'gives Warning when the Maintenance task is not registered' {
            Mock -ModuleName PSBar -CommandName Invoke-Command -MockWith {
                New-EndpointAnswer -ComputerName 'PSBAR-CAFE' -Change @{ TaskState = 'NotRegistered'; LastTaskRunUtc = $null; LastTaskResult = $null }
            }

            $result = Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE'

            $result.Status | Should -Be 'Warning'
            $result.Issues | Should -BeLike 'Task: the Maintenance task is not registered*Install-PSBar*'
        }

        It 'gives Warning when the Maintenance task is disabled' {
            Mock -ModuleName PSBar -CommandName Invoke-Command -MockWith {
                New-EndpointAnswer -ComputerName 'PSBAR-CAFE' -Change @{ TaskState = 'Disabled' }
            }

            (Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE').Issues | Should -BeLike 'Task: the Maintenance task is disabled*Enable-ScheduledTask*'
        }

        It 'gives Warning when the last run did not end with 0' {
            Mock -ModuleName PSBar -CommandName Invoke-Command -MockWith {
                New-EndpointAnswer -ComputerName 'PSBAR-CAFE' -Change @{ LastTaskResult = 2 }
            }

            $result = Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE'

            $result.Status | Should -Be 'Warning'
            $result.Issues | Should -BeLike 'LastRun: the last run of the Maintenance task ended with result 2*'
        }

        It 'gives no LastRun warning for a task that has not run yet' {
            Mock -ModuleName PSBar -CommandName Invoke-Command -MockWith {
                New-EndpointAnswer -ComputerName 'PSBAR-CAFE' -Change @{ LastTaskRunUtc = $null; LastTaskResult = $null }
            }

            @((Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE').Issues | Where-Object { $_ -like 'LastRun:*' }).Count | Should -Be 0
        }

        It 'gives Warning when the last backup is more than two days old' {
            Mock -ModuleName PSBar -CommandName Invoke-Command -MockWith {
                New-EndpointAnswer -ComputerName 'PSBAR-CAFE' -Change @{ LastBackupUtc = (Get-UtcText -HoursAgo 60) }
            }

            (Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE').Issues | Should -BeLike 'Backup: the last backup is from*more than two days ago.'
        }

        It 'gives Warning when there is no backup yet' {
            Mock -ModuleName PSBar -CommandName Invoke-Command -MockWith {
                New-EndpointAnswer -ComputerName 'PSBAR-CAFE' -Change @{ LastBackupUtc = $null }
            }

            (Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE').Issues | Should -BeLike 'Backup: there is no backup yet*'
        }

        It 'gives Warning when the host has a PSBar without Get-PSBarHostStatus' {
            Mock -ModuleName PSBar -CommandName Invoke-Command -MockWith {
                New-EndpointAnswer -ComputerName 'PSBAR-CAFE' -Change @{ TaskState = $null; LastTaskRunUtc = $null; LastTaskResult = $null; LastBackupUtc = $null }
            }

            $result = Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE'

            @($result.Issues).Count | Should -Be 1
            $result.Issues | Should -BeLike 'Task: the Maintenance task could not be checked*'
        }
    }

    Context 'The central host with -IncludeCentral' {
        BeforeEach {
            Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -like '*FROM SchemaVersion*' } -MockWith { $schemaVersion }
            $centralStatus = @{
                TaskState = 'Ready'; LastTaskRunUtc = (Get-UtcText -HoursAgo 5); LastTaskResult = 0; LastBackupUtc = (Get-UtcText -HoursAgo 4)
                LastRunUtc = (Get-UtcText -HoursAgo 5); LastRunStatus = 'Success'
            }
            Mock -ModuleName PSBar -CommandName Get-PSBarHostStatus -MockWith {
                $status = @{ PSTypeName = 'PSBar.HostStatus'; HostName = 'PSBAR-CENTRAL'; HostRole = 'Central'; TaskType = 'DailyRun' }
                foreach ($key in $centralStatus.Keys) { $status[$key] = $centralStatus[$key] }
                [PSCustomObject]$status
            }
        }

        It 'adds the central host as the last object, Healthy after a good nightly run' {
            $results = @(Test-PSBarEndpoint -IncludeCentral)

            $results.Count | Should -Be 3
            $results[2].HostRole | Should -Be 'Central'
            $results[2].Status | Should -Be 'Healthy' -Because (@($results[2].Issues) -join ' ')
            $results[2].LastRunStatus | Should -Be 'Success'
            $results[2].TaskState | Should -Be 'Ready'
            $results[2].SchemaVersion | Should -Be $schemaVersion
        }

        It 'does not check the central host without -IncludeCentral' {
            $results = @(Test-PSBarEndpoint)

            $results.Count | Should -Be 2
            Should -Invoke -ModuleName PSBar -CommandName Get-PSBarHostStatus -Times 0 -Exactly
        }

        It 'gives Warning when the DailyRun task is not registered' {
            $centralStatus.TaskState = 'NotRegistered'
            $centralStatus.LastTaskResult = $null

            $central = @(Test-PSBarEndpoint -IncludeCentral)[-1]

            $central.Status | Should -Be 'Warning'
            @($central.Issues | Where-Object { $_ -like 'Task: the DailyRun task is not registered*Register-PSBarTask -Type DailyRun*' }).Count | Should -Be 1
        }

        It 'gives Warning when the last nightly run failed' {
            $centralStatus.LastRunStatus = 'Failed'
            $centralStatus.LastTaskResult = 2

            $central = @(Test-PSBarEndpoint -IncludeCentral)[-1]

            @($central.Issues | Where-Object { $_ -like 'LastRun: the nightly run of*failed*' }).Count | Should -Be 1
            @($central.Issues | Where-Object { $_ -like 'LastRun: the last run of the DailyRun task ended with result 2*' }).Count | Should -Be 1
        }

        It 'gives Warning when the nightly run never ran' {
            $centralStatus.LastRunStatus = $null
            $centralStatus.LastRunUtc = $null

            (@(Test-PSBarEndpoint -IncludeCentral)[-1]).Issues | Should -BeLike 'LastRun: the nightly run has not run yet*'
        }

        It 'gives Warning when the last nightly run is older than StaleSyncHours' {
            $centralStatus.LastRunUtc = (Get-UtcText -HoursAgo 30)

            (@(Test-PSBarEndpoint -IncludeCentral)[-1]).Issues | Should -BeLike 'LastRun: the last nightly run is from*StaleSyncHours (26 h)*'
        }

        Context 'A gMSA as ServiceAccount (version 1.3.0)' {
            BeforeEach {
                Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith {
                    @{
                        HostRole                  = 'Central'
                        ThrottleLimit             = 5
                        ClockSkewThresholdSeconds = 120
                        StaleSyncHours            = 26
                        ServiceAccount            = 'BAR\gmsa-psbar$'
                        Endpoints                 = @(@{ HostName = 'PSBAR-CAFE'; LocationName = 'Cafetaria' })
                    }
                }
            }

            It 'stays Healthy when the central host can retrieve the password of the gMSA' {
                Mock -ModuleName PSBar -CommandName Test-PSBarGmsaPasswordAccess -MockWith {
                    [PSCustomObject]@{ Account = $Account; Usable = $true; Reason = '' }
                }

                $central = @(Test-PSBarEndpoint -IncludeCentral)[-1]

                $central.Status | Should -Be 'Healthy' -Because (@($central.Issues) -join ' ')
                Should -Invoke -ModuleName PSBar -CommandName Test-PSBarGmsaPasswordAccess -Times 1 -Exactly -ParameterFilter { $Account -eq 'BAR\gmsa-psbar$' }
            }

            It 'gives Warning when the central host cannot retrieve the password of the gMSA' {
                Mock -ModuleName PSBar -CommandName Test-PSBarGmsaPasswordAccess -MockWith {
                    [PSCustomObject]@{ Account = $Account; Usable = $false; Reason = 'Test-ADServiceAccount returned False' }
                }

                $central = @(Test-PSBarEndpoint -IncludeCentral)[-1]

                $central.Status | Should -Be 'Warning'
                @($central.Issues | Where-Object {
                        $_ -like 'ServiceAccount: the central host cannot retrieve the password of the gMSA BAR\gmsa-psbar$*returned False*Install-ADServiceAccount gmsa-psbar$*'
                    }).Count | Should -Be 1
            }

            It 'suggests Register-PSBarTask without -Credential for a gMSA' {
                Mock -ModuleName PSBar -CommandName Test-PSBarGmsaPasswordAccess -MockWith {
                    [PSCustomObject]@{ Account = $Account; Usable = $true; Reason = '' }
                }
                $centralStatus.TaskState = 'NotRegistered'
                $centralStatus.LastTaskResult = $null

                $central = @(Test-PSBarEndpoint -IncludeCentral)[-1]

                @($central.Issues | Where-Object { $_ -like '*Register-PSBarTask -Type DailyRun (a gMSA needs no -Credential)*' }).Count | Should -Be 1
                @($central.Issues | Where-Object { $_ -like '*Get-Credential*' }).Count | Should -Be 0
            }

            It 'does not check a user account with Test-ADServiceAccount' {
                Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith {
                    @{ HostRole = 'Central'; ThrottleLimit = 5; ClockSkewThresholdSeconds = 120; StaleSyncHours = 26
                       ServiceAccount = 'BAR\svc-psbar'; Endpoints = @(@{ HostName = 'PSBAR-CAFE'; LocationName = 'Cafetaria' }) }
                }
                Mock -ModuleName PSBar -CommandName Test-PSBarGmsaPasswordAccess -MockWith { throw 'not expected' }

                $central = @(Test-PSBarEndpoint -IncludeCentral)[-1]

                $central.Status | Should -Be 'Healthy' -Because (@($central.Issues) -join ' ')
                Should -Invoke -ModuleName PSBar -CommandName Test-PSBarGmsaPasswordAccess -Times 0 -Exactly
            }
        }
    }

    Context 'Drift (version 1.2.0)' {
        It 'counts the drift of a host, with an issue for every Critical drift' {
            Mock -ModuleName PSBar -CommandName Get-PSBarDrift -MockWith {
                [PSCustomObject]@{ PSTypeName = 'PSBar.Drift'; HostName = 'PSBAR-CAFE'; Reachable = $true; InDesiredState = $false; Resource = 'Configuration'; Severity = 'Critical'; Expected = 'hash A'; Actual = 'hash B'; Message = '' }
                [PSCustomObject]@{ PSTypeName = 'PSBar.Drift'; HostName = 'PSBAR-CAFE'; Reachable = $true; InDesiredState = $false; Resource = 'EventLogSource'; Severity = 'Warning'; Expected = 'present'; Actual = 'missing'; Message = '' }
            }

            $result = Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE'

            $result.DriftCount | Should -Be 2
            $result.Status | Should -Be 'Warning'
            @($result.Issues | Where-Object { $_ -like 'Drift:*' }).Count | Should -Be 1
            $result.Issues | Should -Contain 'Drift: Configuration is not as desired: expected hash A, found hash B. Run Repair-PSBarEndpoint -ComputerName PSBAR-CAFE.'
        }

        It 'only counts drift of severity Warning, without an issue' {
            Mock -ModuleName PSBar -CommandName Get-PSBarDrift -MockWith {
                [PSCustomObject]@{ PSTypeName = 'PSBar.Drift'; HostName = 'PSBAR-CAFE'; Reachable = $true; InDesiredState = $false; Resource = 'MaintenanceTask'; Severity = 'Warning'; Expected = 'enabled'; Actual = 'Disabled'; Message = '' }
            }

            $result = Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE'

            $result.DriftCount | Should -Be 1
            $result.Status | Should -Be 'Healthy'
        }

        It 'gives DriftCount 0 for a host in its desired state, and none for the central host' {
            Mock -ModuleName PSBar -CommandName Get-PSBarHostStatus -MockWith { [PSCustomObject]@{ TaskState = 'Ready'; LastTaskResult = 0 } }
            Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -like '*FROM SchemaVersion*' } -MockWith { 1 }

            $results = @(Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE' -IncludeCentral)

            $results[0].DriftCount | Should -Be 0
            $results[1].HostRole | Should -Be 'Central'
            $results[1].DriftCount | Should -BeNullOrEmpty
        }

        It 'reports a drift check that fails as an issue, and still checks the rest' {
            Mock -ModuleName PSBar -CommandName Get-PSBarDrift -MockWith { throw 'The resource in Get-PSBarXResource.ps1 does not keep to the contract.' }

            $result = Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE'

            $result.Status | Should -Be 'Warning'
            $result.DriftCount | Should -BeNullOrEmpty
            $result.Issues | Should -Contain 'Drift: the desired state could not be compared: The resource in Get-PSBarXResource.ps1 does not keep to the contract.'
            $result.InstalledVersion | Should -Be $moduleVersion
        }
    }
}
