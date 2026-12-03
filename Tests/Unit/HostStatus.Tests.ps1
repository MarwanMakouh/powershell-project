BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force
    $savedProgramData = $env:ProgramData

    # Writes a JSON file in the runs folder, as Invoke-PSBarMaintenance and Invoke-PSBarScheduledRun do.
    function Set-RunFile {
        param ([string]$Name, [hashtable]$Content)
        $folder = Join-Path -Path $env:ProgramData -ChildPath 'PSBar\runs'
        $null = New-Item -Path $folder -ItemType Directory -Force
        $Content | ConvertTo-Json | Set-Content -Path (Join-Path -Path $folder -ChildPath $Name)
    }
}

AfterAll {
    $env:ProgramData = $savedProgramData
}

Describe 'Get-PSBarHostStatus' {
    BeforeEach {
        $env:ProgramData = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
        Mock -ModuleName PSBar -CommandName Assert-PSBarPermission -MockWith { }
        $hostRole = 'Endpoint'
        Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith { @{ HostRole = $hostRole; ScheduleTime = '02:30'; ServiceAccount = 'BAR\svc-psbar' } }
        Mock -ModuleName PSBar -CommandName Get-ScheduledTask -MockWith { [PSCustomObject]@{ TaskName = $TaskName; State = 'Ready' } }
        Mock -ModuleName PSBar -CommandName Get-ScheduledTaskInfo -MockWith {
            [PSCustomObject]@{ LastRunTime = [DateTime]::new(2026, 12, 3, 3, 30, 5, [DateTimeKind]::Utc).ToLocalTime(); LastTaskResult = 0 }
        }
        # No task history, unless a test gives it.
        Mock -ModuleName PSBar -CommandName Get-WinEvent -MockWith { }

        # Event 101 "failed to start" as Get-WinEvent returns it: the data is in the XML.
        function New-StartFailure {
            param ([string]$TaskName, [datetime]$Time, [string]$ResultCode = '2147943785')
            $xml = "<Event xmlns='http://schemas.microsoft.com/win/2004/08/events/event'><EventData>" +
                   "<Data Name='TaskName'>$TaskName</Data><Data Name='UserContext'>BAR\svc-psbar</Data>" +
                   "<Data Name='ResultCode'>$ResultCode</Data></EventData></Event>"
            $event = [PSCustomObject]@{ Id = 101; TimeCreated = $Time; Xml = $xml }
            $event | Add-Member -MemberType ScriptMethod -Name ToXml -Value { $this.Xml }
            $event
        }
    }

    It 'reads the Maintenance task on a bar location, with its last run in UTC' {
        $status = Get-PSBarHostStatus

        $status.PSObject.TypeNames | Should -Contain 'PSBar.HostStatus'
        $status.TaskType | Should -Be 'Maintenance'
        $status.TaskState | Should -Be 'Ready'
        $status.LastTaskRunUtc | Should -Be '2026-12-03T03:30:05Z'
        $status.LastTaskResult | Should -Be 0
        Should -Invoke -ModuleName PSBar -CommandName Get-ScheduledTask -Times 1 -Exactly -ParameterFilter {
            ($TaskPath -eq '\PSBar\') -and ($TaskName -eq 'PSBar Maintenance')
        }
    }

    It 'reads the DailyRun task on the central host' {
        $hostRole = 'Central'

        (Get-PSBarHostStatus).TaskType | Should -Be 'DailyRun'
        Should -Invoke -ModuleName PSBar -CommandName Get-ScheduledTask -Times 1 -Exactly -ParameterFilter { $TaskName -eq 'PSBar DailyRun' }
    }

    It 'gives NotRegistered when the task does not exist' {
        Mock -ModuleName PSBar -CommandName Get-ScheduledTask -MockWith {
            Write-Error -Message 'No MSFT_ScheduledTask objects found.' -Category ObjectNotFound -ErrorAction Stop
        }

        $status = Get-PSBarHostStatus

        $status.TaskState | Should -Be 'NotRegistered'
        $status.LastTaskRunUtc | Should -BeNullOrEmpty
    }

    It 'gives Unknown when the task cannot be read for another reason' {
        Mock -ModuleName PSBar -CommandName Get-ScheduledTask -MockWith {
            Write-Error -Message 'Access is denied.' -Category PermissionDenied -ErrorAction Stop
        }

        (Get-PSBarHostStatus).TaskState | Should -Be 'Unknown'
    }

    It 'reports Disabled, and Queued as Running' {
        Mock -ModuleName PSBar -CommandName Get-ScheduledTask -MockWith { [PSCustomObject]@{ State = 'Disabled' } }
        (Get-PSBarHostStatus).TaskState | Should -Be 'Disabled'

        Mock -ModuleName PSBar -CommandName Get-ScheduledTask -MockWith { [PSCustomObject]@{ State = 'Queued' } }
        (Get-PSBarHostStatus).TaskState | Should -Be 'Running'
    }

    It 'gives no last run and no result for a task that never ran' {
        Mock -ModuleName PSBar -CommandName Get-ScheduledTaskInfo -MockWith {
            [PSCustomObject]@{ LastRunTime = [DateTime]::new(1999, 11, 30); LastTaskResult = 267011 }
        }

        $status = Get-PSBarHostStatus

        $status.LastTaskRunUtc | Should -BeNullOrEmpty
        $status.LastTaskResult | Should -BeNullOrEmpty
    }

    It 'reports a start that failed at the logon, which Task Scheduler does not show as a run' {
        $hostRole = 'Central'
        Mock -ModuleName PSBar -CommandName Get-ScheduledTaskInfo -MockWith { [PSCustomObject]@{ LastRunTime = [DateTime]::new(1999, 11, 30); LastTaskResult = 267011 } }
        $failedAt = [DateTime]::new(2026, 12, 3, 21, 16, 2, [DateTimeKind]::Utc)
        Mock -ModuleName PSBar -CommandName Get-WinEvent -MockWith {
            New-StartFailure -TaskName '\PSBar\PSBar Maintenance' -Time $failedAt.AddHours(-1).ToLocalTime()
            New-StartFailure -TaskName '\PSBar\PSBar DailyRun' -Time $failedAt.ToLocalTime()
        }

        $status = Get-PSBarHostStatus

        $status.LastTaskResult | Should -Be 2147943785
        $status.LastTaskRunUtc | Should -Be '2026-12-03T21:16:02Z'
        Should -Invoke -ModuleName PSBar -CommandName Get-WinEvent -Times 1 -Exactly -ParameterFilter {
            ($FilterHashtable.LogName -eq 'Microsoft-Windows-TaskScheduler/Operational') -and ($FilterHashtable.Id -eq 101)
        }
    }

    It 'ignores a failed start that is older than the last run' {
        Mock -ModuleName PSBar -CommandName Get-WinEvent -MockWith {
            New-StartFailure -TaskName '\PSBar\PSBar Maintenance' -Time ([DateTime]::new(2026, 12, 2, 3, 30, 0, [DateTimeKind]::Utc).ToLocalTime())
        }

        $status = Get-PSBarHostStatus

        $status.LastTaskResult | Should -Be 0
        $status.LastTaskRunUtc | Should -Be '2026-12-03T03:30:05Z'
    }

    It 'reads the last backup from last-maintenance.json as ISO 8601 text, also on PowerShell 7' {
        Set-RunFile -Name 'last-maintenance.json' -Content @{ Status = 'Success'; BackupUtc = '2026-12-03T03:30:12Z' }

        $status = Get-PSBarHostStatus

        $status.LastBackupUtc | Should -BeExactly '2026-12-03T03:30:12Z'
        $status.LastMaintenanceStatus | Should -Be 'Success'
    }

    It 'reads the last nightly run from last-run.json on the central host' {
        $hostRole = 'Central'
        Set-RunFile -Name 'last-run.json' -Content @{ Status = 'CompletedWithWarnings'; StartedUtc = '2026-12-03T02:30:00Z' }

        $status = Get-PSBarHostStatus

        $status.LastRunStatus | Should -Be 'CompletedWithWarnings'
        $status.LastRunUtc | Should -BeExactly '2026-12-03T02:30:00Z'
    }

    It 'gives empty values when the JSON files do not exist' {
        $status = Get-PSBarHostStatus

        $status.LastBackupUtc | Should -BeNullOrEmpty
        $status.LastMaintenanceStatus | Should -BeNullOrEmpty
        $status.LastRunStatus | Should -BeNullOrEmpty
    }

    It 'refuses without the Manager role' {
        Mock -ModuleName PSBar -CommandName Assert-PSBarPermission -MockWith { throw 'Access denied: Get-PSBarHostStatus needs the PSBar role Manager.' }

        { Get-PSBarHostStatus } | Should -Throw -ExpectedMessage '*Manager*'
    }
}
