function Get-PSBarMaintenanceTaskResource {
    <#
    .SYNOPSIS
        Desired state resource MaintenanceTask: the nightly maintenance task
        of the bar location exists, is enabled and starts at the right time.

    .DESCRIPTION
        Severity Warning: without the task PSBar still works, but there are
        no new backups and old logs stay.

          Get   reads the task TaskName in TaskPath (\PSBar\PSBar Maintenance)
                with Get-ScheduledTask: whether it exists, its state, and the
                start time of its trigger as HH:mm, read the same way as
                Register-PSBarTask does. The task runs as SYSTEM, so an
                account without administrator rights (the service account of
                the nightly run) cannot see it: then Unknown says so, and the
                state is reported as unknown instead of as drift.
          Test  the task exists, is not Disabled, and starts at TaskTime of
                the desired state.
          Set   imports the installed PSBar on the bar location and runs
                Register-PSBarTask -Type Maintenance -Force: that registers
                the task again with the settings of the configuration of the
                bar location. Then Enable-ScheduledTask, for a task that was
                disabled. So the Configuration resource must be right first:
                the time comes from ScheduleTime in that file.

        See Get-PSBarDesiredStateResource for the contract.

    .EXAMPLE
        $resource = Get-PSBarMaintenanceTaskResource
        Invoke-Command -ComputerName PSBAR-AFD1 -ScriptBlock $resource.Get -ArgumentList $desired

        Shows the maintenance task of PSBAR-AFD1.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param ()

    @{
        Name      = 'MaintenanceTask'
        Severity  = 'Warning'
        SetRunsOn = 'Host'

        Get       = {
            param ($Desired)
            # The task runs as SYSTEM: an account without administrator rights,
            # such as the service account of the nightly run, cannot see it.
            # Then the state is unknown, not missing.
            $identity  = [Security.Principal.WindowsIdentity]::GetCurrent()
            $isAdmin   = (New-Object -TypeName Security.Principal.WindowsPrincipal -ArgumentList $identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
            $unknown   = ''
            $task = $null
            try {
                $task = Get-ScheduledTask -TaskPath $Desired.TaskPath -TaskName $Desired.TaskName -ErrorAction Stop
            }
            catch {
                if ($isAdmin) { $task = $null }
                else { $unknown = "$($identity.Name) has no administrator rights and cannot read the task: $($_.Exception.Message)" }
            }
            $exists = $null -ne $task
            $state  = $null
            $time   = $null
            if ($exists) {
                $state = [string]$task.State
                $trigger = @($task.Triggers) | Select-Object -First 1
                if ($trigger -and $trigger.StartBoundary) {
                    $culture = [Globalization.CultureInfo]::InvariantCulture
                    $time = ([DateTime]::Parse([string]$trigger.StartBoundary, $culture)).ToString('HH:mm', $culture)
                }
            }
            New-Object -TypeName PSObject -Property @{
                Exists  = $exists
                State   = $state
                Enabled = ($exists -and ($state -ne 'Disabled'))
                Time    = $time
                Unknown = $unknown
            }
        }

        Test      = {
            param ($Desired, $Actual)
            ([bool]$Actual.Exists) -and ([bool]$Actual.Enabled) -and ([string]$Actual.Time -eq [string]$Desired.TaskTime)
        }

        Set       = {
            param ($Desired)
            $module = Import-Module -Name PSBar -PassThru -ErrorAction Stop
            $null = & $module { Register-PSBarTask -Type Maintenance -Force -Confirm:$false -ErrorAction Stop }
            $null = Enable-ScheduledTask -TaskPath $Desired.TaskPath -TaskName $Desired.TaskName -ErrorAction Stop
        }

        Report    = {
            param ($Desired, $Actual)
            $found = 'unknown'
            if ($null -ne $Actual) {
                if (-not $Actual.Exists) { $found = 'no task' }
                else { $found = "$($Actual.State), daily at $($Actual.Time)" }
            }
            @{ Expected = "$($Desired.TaskPath)$($Desired.TaskName), enabled, daily at $($Desired.TaskTime)"; Actual = $found }
        }
    }
}
