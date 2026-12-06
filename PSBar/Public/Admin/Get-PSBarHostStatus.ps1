function Get-PSBarHostStatus {
    <#
    .SYNOPSIS
        Returns the status of the scheduled task and the last runs on this host.

    .DESCRIPTION
        Needs the Manager role; it only reads, and only on this computer.
        Test-PSBarEndpoint runs it on every bar location through remoting,
        and on the central host with -IncludeCentral.

        The task of this host: DailyRun on the central host, Maintenance on a
        bar location (see Register-PSBarTask). From Task Scheduler:

          TaskState       NotRegistered, Disabled, Ready, Running (Queued
                          counts as Running), or Unknown when the task cannot
                          be read (for example without the right to see it)
          LastTaskRunUtc  when it last started (empty: never)
          LastTaskResult  its exit code: 0 Success, 1 CompletedWithWarnings,
                          2 Failed, or another Windows code (empty: never run)

        A start that fails at the logon (for example 0x80070569: the account
        may not log on as a batch job) does not change the last run time or
        result in Task Scheduler. So the task history (event 101 "failed to
        start" in Microsoft-Windows-TaskScheduler/Operational, of the last 7
        days) is read too: a failed start that is newer than the last run
        becomes LastTaskRunUtc and LastTaskResult (the error code). When the
        history is off or cannot be read, this check is skipped.

        From the JSON files in $env:ProgramData\PSBar\runs:

          LastBackupUtc, LastMaintenanceStatus   last-maintenance.json
          LastRunUtc, LastRunStatus              last-run.json (central host)

        A missing file gives empty values. The times are text in ISO 8601
        UTC, also on PowerShell 7, where ConvertFrom-Json turns dates into
        DateTime values.

        Returns one PSBar.HostStatus object.

    .EXAMPLE
        Get-PSBarHostStatus

        Shows the task and the last backup of this host.

    .EXAMPLE
        Invoke-Command -ComputerName PSBAR-CAFE -ScriptBlock { Import-Module PSBar; Get-PSBarHostStatus }

        The same for a bar location, through remoting.

    .NOTES
        Role:     Manager.
        Runs on:  The central host or a bar location (it reads its own
                  task).
        Changes:  Nothing, it only reads.

        A common start failure is 0x80070569 (2147943785): the service
        account may not log on as a batch job. Register-PSBarTask -Type
        DailyRun grants that right again, also for a task that exists
        already.

    .LINK
        about_PSBar
    #>
    [CmdletBinding()]
    [OutputType('PSBar.HostStatus')]
    param ()

    Assert-PSBarPermission -Role Manager
    $config  = Get-PSBarConfig -ErrorAction Stop
    $iso     = 'yyyy-MM-ddTHH:mm:ssZ'
    $culture = [Globalization.CultureInfo]::InvariantCulture

    # A time from a JSON file, as ISO 8601 UTC text: a string, or a DateTime on PowerShell 7.
    $toUtcText = {
        param ($value)
        if ($null -eq $value) { return $null }
        if ($value -is [datetime]) {
            if ($value.Kind -eq [DateTimeKind]::Unspecified) { $value = [DateTime]::SpecifyKind($value, [DateTimeKind]::Utc) }
            return $value.ToUniversalTime().ToString($iso, $culture)
        }
        $text = [string]$value
        if ([string]::IsNullOrWhiteSpace($text)) { return $null }
        [DateTime]::Parse($text, $culture, [Globalization.DateTimeStyles]'AdjustToUniversal, AssumeUniversal').ToString($iso, $culture)
    }
    $readJson = {
        param ($name)
        $file = Join-Path -Path $env:ProgramData -ChildPath "PSBar\runs\$name"
        if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { return $null }
        try {
            Get-Content -LiteralPath $file -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        }
        catch {
            Write-Warning "$file could not be read: $($_.Exception.Message)"
            $null
        }
    }

    # --- The task of this host -------------------------------------------------------------
    $taskType = 'Maintenance'
    if ($config.HostRole -eq 'Central') { $taskType = 'DailyRun' }
    $definition = Get-PSBarTaskDefinition -Type $taskType -Config $config

    $taskState  = 'NotRegistered'
    $lastRunUtc = $null
    $lastResult = $null
    $lastRunLocal = $null
    try {
        $task = Get-ScheduledTask -TaskPath $definition.TaskPath -TaskName $definition.TaskName -ErrorAction Stop
        $taskState = [string]$task.State
        if ($taskState -eq 'Queued') { $taskState = 'Running' }
        if (@('Disabled', 'Ready', 'Running') -notcontains $taskState) { $taskState = 'Unknown' }
        $info = Get-ScheduledTaskInfo -TaskPath $definition.TaskPath -TaskName $definition.TaskName -ErrorAction Stop
        # Task Scheduler shows "never" as a date in 1999 and result 0x41303 (267011).
        if (($null -ne $info.LastRunTime) -and ([datetime]$info.LastRunTime).Year -ge 2000) {
            $lastRunLocal = [datetime]$info.LastRunTime
            $lastRunUtc = $lastRunLocal.ToUniversalTime().ToString($iso, $culture)
            if ([int64]$info.LastTaskResult -ne 267011) { $lastResult = [int64]$info.LastTaskResult }
        }
    }
    catch {
        if ($_.CategoryInfo.Category -ne [System.Management.Automation.ErrorCategory]::ObjectNotFound) {
            $taskState = 'Unknown'
            Write-Verbose "The task $($definition.TaskPath)$($definition.TaskName) could not be read: $($_.Exception.Message)"
        }
    }

    # --- A start that failed at the logon, from the task history ----------------------------
    if (@('NotRegistered', 'Unknown') -notcontains $taskState) {
        try {
            $fullName = "$($definition.TaskPath)$($definition.TaskName)"
            $failure = Get-WinEvent -ErrorAction Stop -MaxEvents 200 -FilterHashtable @{
                LogName = 'Microsoft-Windows-TaskScheduler/Operational'; Id = 101; StartTime = (Get-Date).AddDays(-7)
            } | ForEach-Object {
                # The event data by name, not the message text, which depends on the language of Windows.
                $data = @{}
                foreach ($item in @(([xml]$_.ToXml()).Event.EventData.Data)) { $data[[string]$item.Name] = [string]$item.'#text' }
                if ($data['TaskName'] -eq $fullName) {
                    New-Object -TypeName PSObject -Property @{ Time = $_.TimeCreated; ResultCode = $data['ResultCode'] }
                }
            } | Sort-Object -Property Time -Descending | Select-Object -First 1
            if (($null -ne $failure) -and (($null -eq $lastRunLocal) -or ($failure.Time -gt $lastRunLocal))) {
                $lastRunUtc = ([datetime]$failure.Time).ToUniversalTime().ToString($iso, $culture)
                $lastResult = [int64]$failure.ResultCode
            }
        }
        catch {
            Write-Verbose "The task history could not be read (it may be off): $($_.Exception.Message)"
        }
    }

    # --- The last runs ---------------------------------------------------------------------
    $maintenance = & $readJson 'last-maintenance.json'
    $dailyRun    = $null
    if ($taskType -eq 'DailyRun') { $dailyRun = & $readJson 'last-run.json' }

    [PSCustomObject]@{
        PSTypeName            = 'PSBar.HostStatus'
        HostName              = $env:COMPUTERNAME
        HostRole              = [string]$config.HostRole
        TaskType              = $taskType
        TaskState             = $taskState
        LastTaskRunUtc        = $lastRunUtc
        LastTaskResult        = $lastResult
        LastBackupUtc         = $(if ($maintenance) { & $toUtcText $maintenance.BackupUtc })
        LastMaintenanceStatus = $(if ($maintenance) { [string]$maintenance.Status })
        LastRunUtc            = $(if ($dailyRun) { & $toUtcText $dailyRun.StartedUtc })
        LastRunStatus         = $(if ($dailyRun) { [string]$dailyRun.Status })
        CheckedUtc            = [DateTime]::UtcNow.ToString($iso, $culture)
    }
}
