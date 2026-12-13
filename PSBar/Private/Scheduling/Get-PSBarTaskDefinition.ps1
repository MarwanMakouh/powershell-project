function Get-PSBarTaskDefinition {
    <#
    .SYNOPSIS
        Returns how a PSBar scheduled task must look.

    .DESCRIPTION
        One place for the settings of the two scheduled tasks, used by
        Register-PSBarTask, Unregister-PSBarTask and Get-PSBarHostStatus:

          DailyRun     Invoke-PSBarScheduledRun on the central host, as the
                       ServiceAccount with its stored password (LogonType
                       Password, RunLevel Limited), daily at ScheduleTime,
                       at most 2 hours. A gMSA as ServiceAccount has the
                       same LogonType Password, without a stored password
                       (see Register-PSBarTask)
          Maintenance  Invoke-PSBarMaintenance on every host, as SYSTEM
                       (RunLevel Highest), daily one hour after ScheduleTime,
                       at most 1 hour

        Both are in the task folder \PSBar\ and start the same script,
        $env:ProgramData\PSBar\bin\Invoke-PSBarTask.ps1, with
        powershell.exe -NoProfile -NonInteractive -File, without an
        execution policy parameter: a local script may run under RemoteSigned.

        Returns a hashtable with Type, TaskPath, TaskName, Time (HH:mm, local
        time), Account, LogonType, RunLevel, TimeLimit (ISO 8601 duration as
        Task Scheduler stores it), Execute, Arguments and ScriptPath.

    .PARAMETER Type
        DailyRun or Maintenance.

    .PARAMETER Config
        The PSBar configuration. Default: Get-PSBarConfig.

    .EXAMPLE
        (Get-PSBarTaskDefinition -Type Maintenance).Time

        Returns '03:30' with the default ScheduleTime '02:30'.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateSet('DailyRun', 'Maintenance')]
        [string]$Type,

        [hashtable]$Config
    )

    if (-not $PSBoundParameters.ContainsKey('Config')) { $Config = Get-PSBarConfig -ErrorAction Stop }
    $scheduleTime = [string]$Config.ScheduleTime
    if ([string]::IsNullOrWhiteSpace($scheduleTime)) { $scheduleTime = [string](Get-PSBarConfigDefault).ScheduleTime }
    $start = [TimeSpan]::ParseExact($scheduleTime, 'hh\:mm', [Globalization.CultureInfo]::InvariantCulture)

    $scriptPath = Join-Path -Path $env:ProgramData -ChildPath 'PSBar\bin\Invoke-PSBarTask.ps1'
    $definition = @{
        Type       = $Type
        TaskPath   = '\PSBar\'
        TaskName   = "PSBar $Type"
        ScriptPath = $scriptPath
        Execute    = Join-Path -Path $env:SystemRoot -ChildPath 'System32\WindowsPowerShell\v1.0\powershell.exe'
        Arguments  = "-NoProfile -NonInteractive -File `"$scriptPath`" -Type $Type"
    }
    if ($Type -eq 'DailyRun') {
        $definition.Time      = '{0:hh\:mm}' -f $start
        $definition.Account   = [string]$Config.ServiceAccount
        $definition.LogonType = 'Password'
        $definition.RunLevel  = 'Limited'
        $definition.TimeLimit = 'PT2H'
    }
    else {
        # One hour later, also past midnight: 23:30 becomes 00:30.
        $definition.Time      = '{0:hh\:mm}' -f [TimeSpan]::FromMinutes(($start.TotalMinutes + 60) % 1440)
        $definition.Account   = 'SYSTEM'
        $definition.LogonType = 'ServiceAccount'
        $definition.RunLevel  = 'Highest'
        $definition.TimeLimit = 'PT1H'
    }
    $definition
}
