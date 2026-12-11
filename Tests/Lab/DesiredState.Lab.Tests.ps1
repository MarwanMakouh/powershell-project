# Lab tests: run against the real lab, on PSBAR-CENTRAL, as an account with the
# Admin role (for example BAR\Administrator, member of PSBar-Admins), after
# Deployment.Lab.Tests.ps1 (PSBar 1.2.0 on every host).
#
#   Invoke-Pester -Path C:\PSBar\Tests\Lab\DesiredState.Lab.Tests.ps1 -TagFilter Lab -Output Detailed
#
# In a remote session (Enter-PSSession), start a new powershell.exe for the
# tests: Pester with mocks needs more nested calls than a remote session allows
# (ScriptCallDepthException). See docs\probleemoplossing.md.
#
# They change the lab: on PSBAR-CAFE the Maintenance task and the event source
# of PSBar are removed, so there is drift to find. Repair-PSBarEndpoint puts
# both back. AfterAll puts them back too when the repair did not, so the test
# can run again.
#
# Tagged 'Lab': Invoke-PSBarTests.ps1 (and so the CI) skips them by default.
# All code is inside BeforeAll and It, never at the top of the file: Pester
# runs the top of every file during discovery, also when the tag is skipped.

Describe 'Desired state in the lab' -Tag 'Lab' {
    BeforeAll {
        $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
        Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

        $config = Get-PSBarConfig -Force
        if ($config.HostRole -ne 'Central') {
            throw "The lab tests run on the central host; this computer has HostRole '$($config.HostRole)'."
        }
        $cafe = 'PSBAR-CAFE'
        $endpointNames = @(InModuleScope PSBar { Get-PSBarEndpointList } | ForEach-Object { $_.HostName })
        if ($endpointNames -notcontains $cafe) {
            throw "$cafe is not one of the bar locations of the central host."
        }
        $source = [string]$config.EventLogSource

        # 1. Make drift on the cafetaria: no Maintenance task, no event source.
        Invoke-Command -ComputerName $cafe -ErrorAction Stop -ArgumentList $source -ScriptBlock {
            param ($eventSource)
            Unregister-ScheduledTask -TaskPath '\PSBar\' -TaskName 'PSBar Maintenance' -Confirm:$false -ErrorAction SilentlyContinue
            if ([System.Diagnostics.EventLog]::SourceExists($eventSource)) {
                [System.Diagnostics.EventLog]::DeleteEventSource($eventSource)
            }
        }

        # 2. Find it, repair it, and look again.
        $before = @(Test-PSBarConfiguration -ComputerName $cafe)
        $repair = @(Repair-PSBarEndpoint -ComputerName $cafe -Confirm:$false)
        $after  = @(Test-PSBarConfiguration -ComputerName $cafe)
        $again  = @(Repair-PSBarEndpoint -ComputerName $cafe -Confirm:$false)
    }

    AfterAll {
        # Whatever the repair did: the task and the event source are back
        # afterwards, so this file can run again and the other tests find a
        # normal host.
        Invoke-Command -ComputerName $cafe -ErrorAction SilentlyContinue -ArgumentList $source -ScriptBlock {
            param ($eventSource)
            $module = Import-Module -Name PSBar -PassThru -ErrorAction Stop
            if (-not (Get-ScheduledTask -TaskPath '\PSBar\' -TaskName 'PSBar Maintenance' -ErrorAction SilentlyContinue)) {
                $null = & $module { Register-PSBarTask -Type Maintenance -Confirm:$false -ErrorAction Stop }
            }
            if (-not [System.Diagnostics.EventLog]::SourceExists($eventSource)) {
                $null = & $module { param ($name) Register-PSBarEventSource -Source $name -ErrorAction Stop } $eventSource
            }
        }
    }

    It 'finds the missing Maintenance task and the missing event source as drift' {
        $drift = @($before | Where-Object { $_.InDesiredState -eq $false })
        $resources = @($drift | ForEach-Object { $_.Resource })

        $resources | Should -Contain 'MaintenanceTask' -Because ($before | Out-String)
        $resources | Should -Contain 'EventLogSource'
        ($drift | Where-Object { $_.Resource -eq 'MaintenanceTask' }).Actual | Should -Be 'no task'
        ($drift | Where-Object { $_.Resource -eq 'EventLogSource' }).Actual | Should -Be 'missing'
        ($drift | Where-Object { $_.Resource -eq 'MaintenanceTask' }).Severity | Should -Be 'Warning'
    }

    It 'repairs both with Repair-PSBarEndpoint' {
        foreach ($resource in 'MaintenanceTask', 'EventLogSource') {
            $result = $repair | Where-Object { $_.Resource -eq $resource }
            $result.Status | Should -Be 'Repaired' -Because "$resource`: $($result.Message)"
        }
        @($repair | Where-Object { $_.Status -ne 'Repaired' }).Count | Should -Be 0 -Because ($repair | Format-Table HostName, Resource, Status, Message -AutoSize | Out-String)
    }

    It 'finds the cafetaria in its desired state afterwards' {
        $after.Count | Should -Be 1 -Because ($after | Format-Table HostName, InDesiredState, Resource, Expected, Actual, Message -AutoSize | Out-String)
        $after[0].HostName | Should -Be $cafe
        $after[0].InDesiredState | Should -BeTrue
    }

    It 'does nothing when it runs again: idempotent' {
        $again.Count | Should -Be 0
    }

    It 'shows no drift in Test-PSBarEndpoint any more' {
        $status = Test-PSBarEndpoint -ComputerName $cafe

        $status.DriftCount | Should -Be 0
        @($status.Issues | Where-Object { $_ -like 'Drift:*' }).Count | Should -Be 0
    }
}
