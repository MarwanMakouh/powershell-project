# Lab tests: run against the real lab, on PSBAR-CENTRAL, as an account with the
# Admin role and administrator rights (for example BAR\Administrator, member of
# PSBar-Admins), after Deployment.Lab.Tests.ps1.
#
#   Invoke-Pester -Path C:\PSBar\Tests\Lab -TagFilter Lab -Output Detailed
#
# Before the first run (see docs or the commands given with this test):
#   - the configuration of the central host has ServiceAccount 'BAR\svc-psbar'
#     (Initialize-PSBarCentral -ServiceAccount ... -Force), and Mail with
#     DeliveryMethod 'PickupDirectory', a PickupDirectory where svc-psbar may
#     write (for example '%ProgramData%\PSBar\export\mail') and To
#   - svc-psbar is a member of PSBar-Managers (lab\Initialize-PSBarLabDirectory.ps1)
#   - the bar locations were installed with this version (Install-PSBar -Force),
#     which registers their Maintenance task
#
# They change the lab: they install PSBar for all users on the central host,
# register (or update) the DailyRun task, and start the DailyRun and
# Maintenance tasks now. When the DailyRun task must be created or changed, the
# password of the service account is asked once.
#
# Tagged 'Lab': Invoke-PSBarTests.ps1 (and so the CI) skips them by default.
# All code is inside BeforeAll and It, never at the top of the file: Pester
# runs the top of every file during discovery, also when the tag is skipped,
# and in the CI there is no lab and no configuration.

Describe 'Scheduled tasks in the lab' -Tag 'Lab' {
    BeforeAll {
        $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
        Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

        $config = Get-PSBarConfig -Force
        if ($config.HostRole -ne 'Central') {
            throw "The lab tests run on the central host; this computer has HostRole '$($config.HostRole)'."
        }
        if ([string]::IsNullOrWhiteSpace([string]$config.ServiceAccount)) {
            throw "The configuration has no ServiceAccount. Run Initialize-PSBarCentral -Endpoints ... -ServiceAccount 'BAR\svc-psbar' -Force first."
        }
        if (($config.Mail.DeliveryMethod -ne 'PickupDirectory') -or [string]::IsNullOrWhiteSpace([string]$config.Mail.To)) {
            throw ("The nightly run mails its report: set Mail in $((Get-Item -Path (InModuleScope PSBar { Resolve-PSBarConfigPath })).FullName) to " +
                   "DeliveryMethod 'PickupDirectory', a PickupDirectory where the service account may write (for example '%ProgramData%\PSBar\export\mail') and To.")
        }
        $pickup = [Environment]::ExpandEnvironmentVariables([string]$config.Mail.PickupDirectory)
        $endpointNames = @($config.Endpoints | ForEach-Object { [string]$_.HostName })

        # The scheduled task runs the module for all users: install the code under test there.
        $moduleInstall = InModuleScope PSBar { Copy-PSBarModule -Confirm:$false }

        # Starts a task on this computer (or through remoting on another) and waits until it
        # finished, at most 5 minutes. Returns its state, last run and result.
        $startAndWait = {
            param ($TaskName)
            $start = Get-Date
            Start-ScheduledTask -TaskPath '\PSBar\' -TaskName $TaskName -ErrorAction Stop
            $deadline = $start.AddMinutes(5)
            do {
                Start-Sleep -Seconds 5
                $task = Get-ScheduledTask -TaskPath '\PSBar\' -TaskName $TaskName
                $info = Get-ScheduledTaskInfo -TaskPath '\PSBar\' -TaskName $TaskName
                # 267009 (0x41301): the task is still running.
                $finished = ($task.State -ne 'Running') -and ($info.LastRunTime -ge $start.AddSeconds(-5)) -and ($info.LastTaskResult -ne 267009)
            } until ($finished -or ((Get-Date) -gt $deadline))
            New-Object -TypeName PSObject -Property @{
                Finished       = $finished
                State          = [string]$task.State
                LastRunTime    = $info.LastRunTime
                LastTaskResult = $info.LastTaskResult
                StartedLocal   = $start
            }
        }
    }

    It 'installs PSBar for all users and registers the DailyRun task as the service account' {
        $moduleInstall.Status | Should -BeIn @('Installed', 'Updated', 'Unchanged')

        try {
            $registration = Register-PSBarTask -Type DailyRun -Confirm:$false -ErrorAction Stop
        }
        catch {
            if ($_.Exception.Message -notlike '*-Credential*') { throw }
            # The task must be created or changed: that needs the password of the service account.
            $credential = Get-Credential -UserName $config.ServiceAccount -Message "Password of $($config.ServiceAccount), for the DailyRun task"
            $registration = Register-PSBarTask -Type DailyRun -Credential $credential -Confirm:$false -ErrorAction Stop
        }

        $registration.Status | Should -BeIn @('Created', 'Updated', 'Unchanged')
        $task = Get-ScheduledTask -TaskPath '\PSBar\' -TaskName 'PSBar DailyRun' -ErrorAction Stop
        $task.Principal.UserId.Split('\')[-1] | Should -Be $config.ServiceAccount.Split('\')[-1]
        [string]$task.Principal.LogonType | Should -Be 'Password'
        @($task.Actions)[0].Arguments | Should -Not -BeLike '*Bypass*'
    }

    It 'runs the DailyRun task: result 0 or 1, last-run.json and an .eml in the PickupDirectory' {
        $startUtc = [DateTime]::UtcNow.AddSeconds(-5)

        $run = & $startAndWait 'PSBar DailyRun'

        $lastRunFile = Join-Path -Path $env:ProgramData -ChildPath 'PSBar\runs\last-run.json'
        $errors = Join-Path -Path $env:ProgramData -ChildPath 'PSBar\runs\task-errors.log'
        $because = "result $($run.LastTaskResult) ($('0x{0:X8}' -f [int64]$run.LastTaskResult)), last run $($run.LastRunTime); " +
                   "$(if (Test-Path $errors) { Get-Content -Path $errors -Tail 3 }) $(if (Test-Path $lastRunFile) { Get-Content -Path $lastRunFile -Raw })"
        # Task Scheduler does not record a start that failed at the logon as a run: show its history.
        $history = @(Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-TaskScheduler/Operational'; StartTime = $run.StartedLocal.AddSeconds(-5) } -ErrorAction SilentlyContinue |
                     Where-Object { $_.Message -like '*PSBar DailyRun*' } | ForEach-Object { "[$($_.Id)] $($_.Message)" })
        $run.Finished | Should -BeTrue -Because "the task must finish within 5 minutes ($because $($history -join ' '))"
        [int64]$run.LastTaskResult | Should -BeIn @(0, 1) -Because $because

        Test-Path -Path $lastRunFile | Should -BeTrue
        (Get-Item -Path $lastRunFile).LastWriteTimeUtc | Should -BeGreaterThan $startUtc
        $mails = @(Get-ChildItem -Path $pickup -Filter '*.eml' -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTimeUtc -gt $startUtc })
        $mails.Count | Should -BeGreaterOrEqual 1 -Because "the daily report must be in $pickup"
        Get-Content -Path $mails[0].FullName -Raw | Should -Match '(?m)^Subject: PSBar daily report '
    }

    It 'has the Maintenance task on both bar locations, and a backup after starting it' {
        foreach ($hostName in $endpointNames) {
            $remote = Invoke-Command -ComputerName $hostName -ErrorAction Stop -ArgumentList $startAndWait.ToString() -ScriptBlock {
                param ($startAndWaitText)
                $task = Get-ScheduledTask -TaskPath '\PSBar\' -TaskName 'PSBar Maintenance' -ErrorAction SilentlyContinue
                if ($null -eq $task) {
                    return New-Object -TypeName PSObject -Property @{ Registered = $false; Account = $null; Run = $null; NewBackups = 0 }
                }
                $run = & ([scriptblock]::Create($startAndWaitText)) 'PSBar Maintenance'
                $backups = @(Get-ChildItem -Path (Join-Path -Path $env:ProgramData -ChildPath 'PSBar\backup') -Filter 'psbar-*.db' -ErrorAction SilentlyContinue |
                             Where-Object { $_.LastWriteTime -ge $run.StartedLocal.AddSeconds(-5) })
                New-Object -TypeName PSObject -Property @{
                    Registered = $true
                    Account    = [string]$task.Principal.UserId
                    Run        = $run
                    NewBackups = $backups.Count
                }
            }

            $remote.Registered | Should -BeTrue -Because "$hostName needs the Maintenance task: run Install-PSBar -Force with this version"
            $remote.Account | Should -BeLike '*SYSTEM' -Because $hostName
            $remote.Run.Finished | Should -BeTrue -Because "the Maintenance task of $hostName must finish within 5 minutes"
            [int64]$remote.Run.LastTaskResult | Should -BeIn @(0, 1) -Because "$hostName returned $($remote.Run.LastTaskResult)"
            $remote.NewBackups | Should -BeGreaterOrEqual 1 -Because "$hostName must have a new backup in C:\ProgramData\PSBar\backup"
        }
    }

    It 'shows no warnings about the tasks in Test-PSBarEndpoint -IncludeCentral' {
        $results = @(Test-PSBarEndpoint -IncludeCentral)

        $results.Count | Should -Be ($endpointNames.Count + 1)
        foreach ($result in $results) {
            $taskIssues = @($result.Issues | Where-Object { $_ -like 'Task:*' })
            $taskIssues.Count | Should -Be 0 -Because "$($result.HostName): $($taskIssues -join ' ')"
            $result.TaskState | Should -BeIn @('Ready', 'Running') -Because $result.HostName
            # A task that did not even start (for example 0x80070569) is a task problem too.
            if ($null -ne $result.LastTaskResult) {
                [int64]$result.LastTaskResult | Should -BeIn @(0, 1) -Because "$($result.HostName): $(@($result.Issues | Where-Object { $_ -like 'LastRun:*' }) -join ' ')"
            }
        }
    }
}
