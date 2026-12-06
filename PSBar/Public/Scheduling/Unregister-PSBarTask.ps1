function Unregister-PSBarTask {
    <#
    .SYNOPSIS
        Removes a PSBar scheduled task.

    .DESCRIPTION
        Needs administrator rights and the Admin role. Removes the DailyRun or
        Maintenance task from the task folder \PSBar\. After that the nightly
        run or the maintenance of this host no longer happens, so
        ConfirmImpact is High: it asks for confirmation unless -Confirm:$false
        is given. Supports -WhatIf.

        A task that does not exist gives a warning. The script in
        $env:ProgramData\PSBar\bin stays: the other task uses it too.

        Returns one object with Type, TaskPath, TaskName and Status
        ('Removed'); nothing when the task did not exist.

    .PARAMETER Type
        DailyRun or Maintenance.

    .EXAMPLE
        Unregister-PSBarTask -Type DailyRun

        Asks for confirmation, then removes the nightly run of the central host.

    .EXAMPLE
        Unregister-PSBarTask -Type Maintenance -WhatIf

        Shows which task would be removed from this host, without removing it.

    .NOTES
        Role:     Admin, and administrator rights.
        Runs on:  The central host or a bar location.
        Changes:  Removes the scheduled task.

        The right "Log on as a batch job" of the service account stays.
        Remove it in the Local Security Policy (secpol.msc) when the
        account is no longer used. Register the task again with Register-
        PSBarTask.

    .LINK
        about_PSBar
    #>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
    [OutputType([PSCustomObject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateSet('DailyRun', 'Maintenance')]
        [string]$Type
    )

    if (-not (Test-PSBarAdministrator)) {
        throw 'Unregister-PSBarTask needs administrator rights: start PowerShell with "Run as administrator".'
    }
    Assert-PSBarPermission -Role Admin

    $definition = Get-PSBarTaskDefinition -Type $Type
    $existing = Get-ScheduledTask -TaskPath $definition.TaskPath -TaskName $definition.TaskName -ErrorAction SilentlyContinue
    if ($null -eq $existing) {
        Write-Warning "There is no task $($definition.TaskPath)$($definition.TaskName) on this computer."
        return
    }
    if (-not $PSCmdlet.ShouldProcess("$($definition.TaskPath)$($definition.TaskName)", 'Remove the scheduled task')) { return }

    try {
        Unregister-ScheduledTask -TaskPath $definition.TaskPath -TaskName $definition.TaskName -Confirm:$false -ErrorAction Stop
    }
    catch {
        throw "Removing the task $($definition.TaskPath)$($definition.TaskName) failed: $($_.Exception.Message)"
    }
    Write-PSBarLog -Message "Unregister-PSBarTask: removed $($definition.TaskPath)$($definition.TaskName)." -Level Warning
    [PSCustomObject]@{
        Type     = $Type
        TaskPath = $definition.TaskPath
        TaskName = $definition.TaskName
        Status   = 'Removed'
    }
}
