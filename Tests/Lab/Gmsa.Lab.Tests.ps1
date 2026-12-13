# Lab tests for the gMSA (version 1.3.0): run against the real lab, on
# PSBAR-CENTRAL, as an account with the Admin role and administrator rights
# (for example BAR\Administrator), in a new powershell.exe:
#
#   powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Import-Module Pester -MinimumVersion 6.0.0; Invoke-Pester -Path C:\PSBar\Tests\Lab\Gmsa.Lab.Tests.ps1 -TagFilter Lab -Output Detailed"
#
# Before the first run (see docs/installatie.md, "Overschakelen naar een gMSA"):
#   - lab\New-PSBarLabGmsa.ps1 ran on the Hyper-V host: the gMSA gmsa-psbar
#     exists, is a member of PSBar-Managers and is installed on PSBAR-CENTRAL
#   - the configuration of the central host has ServiceAccount
#     'BAR\gmsa-psbar$' (Set-PSBarConfig -ServiceAccount 'BAR\gmsa-psbar$')
#   - the bar locations got that configuration with Install-PSBar -Force, so
#     the gMSA may connect to them (Remote Management Users)
#   - Mail has DeliveryMethod 'PickupDirectory', with a PickupDirectory under
#     ExportPath (for example '%ProgramData%\PSBar\export\mail'), and To:
#     the gMSA gets Modify on ExportPath, not on other folders
#
# They change the lab: they install PSBar for all users on the central host,
# register (or update) the DailyRun task as the gMSA, and start it now. No
# password is asked: a gMSA has none to give.
#
# Tagged 'Lab': Invoke-PSBarTests.ps1 (and so the CI) skips them by default.
# All code is inside BeforeAll and It, never at the top of the file: Pester
# runs the top of every file during discovery, also when the tag is skipped,
# and in the CI there is no lab and no configuration.

Describe 'The gMSA as account of the nightly run in the lab' -Tag 'Lab' {
    BeforeAll {
        $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
        Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

        $config = Get-PSBarConfig -Force
        if ($config.HostRole -ne 'Central') {
            throw "The lab tests run on the central host; this computer has HostRole '$($config.HostRole)'."
        }
        $serviceAccount = [string]$config.ServiceAccount
        if (-not (InModuleScope PSBar -Parameters @{ Account = $serviceAccount } { Test-PSBarGmsaAccount -Account $Account })) {
            throw ("The ServiceAccount of the configuration is '$serviceAccount', not a gMSA. Run Set-PSBarConfig -ServiceAccount 'BAR\gmsa-psbar$' " +
                   'and Install-PSBar -Force first (docs/installatie.md).')
        }
        if (($config.Mail.DeliveryMethod -ne 'PickupDirectory') -or [string]::IsNullOrWhiteSpace([string]$config.Mail.To)) {
            throw ("The nightly run mails its report: set Mail to DeliveryMethod 'PickupDirectory', a PickupDirectory under ExportPath " +
                   "(for example '%ProgramData%\PSBar\export\mail') and To.")
        }
        $identity  = $serviceAccount.Split('\')[-1]
        $endpoints = @(InModuleScope PSBar -Parameters @{ Config = $config } { Get-PSBarEndpointList -Config $Config })
        $runsFolder = Join-Path -Path $env:ProgramData -ChildPath 'PSBar\runs'

        # The scheduled task runs the module for all users: install the code under test there.
        $moduleInstall = InModuleScope PSBar { Copy-PSBarModule -Confirm:$false }
    }

    It 'can retrieve the password of the gMSA on this host: Test-ADServiceAccount gives True' {
        Import-Module -Name ActiveDirectory -ErrorAction Stop

        Test-ADServiceAccount -Identity $identity | Should -BeTrue -Because 'run lab\New-PSBarLabGmsa.ps1 on the Hyper-V host when it is False'
    }

    It 'registers the DailyRun task as the gMSA, without a password' {
        $moduleInstall.Status | Should -BeIn @('Installed', 'Updated', 'Unchanged')

        $registration = Register-PSBarTask -Type DailyRun -Confirm:$false -ErrorAction Stop

        $registration.Status | Should -BeIn @('Created', 'Updated', 'Unchanged')
        $registration.BatchLogonRight | Should -BeIn @('Added', 'Unchanged')
        $task = Get-ScheduledTask -TaskPath '\PSBar\' -TaskName 'PSBar DailyRun' -ErrorAction Stop
        $task.Principal.UserId.Split('\')[-1] | Should -Be $identity
        [string]$task.Principal.LogonType | Should -Be 'Password'
    }

    It 'runs the nightly run as the gMSA: result 0 or 1 and an updated last-run.json' {
        $start    = Get-Date
        $startUtc = [DateTime]::UtcNow.AddSeconds(-5)
        Start-ScheduledTask -TaskPath '\PSBar\' -TaskName 'PSBar DailyRun' -ErrorAction Stop
        $deadline = $start.AddMinutes(5)
        do {
            Start-Sleep -Seconds 5
            $task = Get-ScheduledTask -TaskPath '\PSBar\' -TaskName 'PSBar DailyRun'
            $info = Get-ScheduledTaskInfo -TaskPath '\PSBar\' -TaskName 'PSBar DailyRun'
            # 267009 (0x41301): the task is still running.
            $finished = ($task.State -ne 'Running') -and ($info.LastRunTime -ge $start.AddSeconds(-5)) -and ($info.LastTaskResult -ne 267009)
        } until ($finished -or ((Get-Date) -gt $deadline))

        $lastRunFile = Join-Path -Path $runsFolder -ChildPath 'last-run.json'
        $errors = Join-Path -Path $runsFolder -ChildPath 'task-errors.log'
        $because = "result $($info.LastTaskResult) ($('0x{0:X8}' -f [int64]$info.LastTaskResult)), last run $($info.LastRunTime); " +
                   "$(if (Test-Path $errors) { Get-Content -Path $errors -Tail 3 })"
        $finished | Should -BeTrue -Because "the task must finish within 5 minutes ($because)"
        [int64]$info.LastTaskResult | Should -BeIn @(0, 1) -Because $because

        Test-Path -Path $lastRunFile | Should -BeTrue
        (Get-Item -Path $lastRunFile).LastWriteTimeUtc | Should -BeGreaterThan $startUtc

        # The copy of this run is a new file: its owner is the account that ran it.
        $copy = Get-ChildItem -Path $runsFolder -Filter 'run-*.json' -File | Where-Object { $_.LastWriteTimeUtc -gt $startUtc } |
                Sort-Object -Property LastWriteTimeUtc -Descending | Select-Object -First 1
        $copy | Should -Not -BeNullOrEmpty -Because 'every run writes run-<time>.json next to last-run.json'
        (Get-Acl -LiteralPath $copy.FullName).Owner.Split('\')[-1] | Should -Be $identity -Because 'the run must have run as the gMSA'
    }

    It 'reached both bar locations in the synchronization of that run' {
        $run = Get-Content -Path (Join-Path -Path $runsFolder -ChildPath 'last-run.json') -Raw | ConvertFrom-Json
        # Windows PowerShell 5.1 keeps the time as text; PowerShell 7 makes it a DateTime.
        if ($run.StartedUtc -is [DateTime]) { $since = $run.StartedUtc.ToUniversalTime() }
        else {
            $since = [DateTime]::Parse([string]$run.StartedUtc, [Globalization.CultureInfo]::InvariantCulture,
                                       [Globalization.DateTimeStyles]'AdjustToUniversal, AssumeUniversal')
        }
        $log = @(Get-PSBarSyncLog -Since $since)

        $endpoints.Count | Should -BeGreaterOrEqual 2
        foreach ($endpoint in $endpoints) {
            $rows = @($log | Where-Object { $_.Location -eq $endpoint.LocationName })
            $rows.Count | Should -BeGreaterOrEqual 1 -Because "the run must have synchronized $($endpoint.HostName)"
            $rows[-1].Status | Should -BeIn @('Synced', 'NothingToSync') -Because ("$($endpoint.HostName): $($rows[-1].Message) " +
                '(Unreachable or access denied: run Install-PSBar -Force, so the gMSA is a member of Remote Management Users there)')
        }
    }

    It 'shows no ServiceAccount warning in Test-PSBarEndpoint -IncludeCentral' {
        $central = @(Test-PSBarEndpoint -IncludeCentral)[-1]

        $central.HostRole | Should -Be 'Central'
        @($central.Issues | Where-Object { $_ -like 'ServiceAccount:*' }).Count | Should -Be 0 -Because (@($central.Issues) -join ' ')
    }
}
