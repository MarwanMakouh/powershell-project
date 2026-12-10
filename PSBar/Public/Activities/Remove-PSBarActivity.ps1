function Remove-PSBarActivity {
    <#
    .SYNOPSIS
        Removes an activity from the calendar.

    .DESCRIPTION
        Deletes the Activity row. Nothing else refers to an activity, so it
        is really deleted. The bar locations lose it with the next catalog
        (Sync-PSBarData): Import-PSBarCatalog removes the activities that are
        no longer in the catalog.

        ConfirmImpact is High, so PowerShell always asks for confirmation;
        use -Confirm:$false to skip that in a script.

    .PARAMETER Id
        The Id (GUID) of the activity. Also accepted from the pipeline, for
        example from Get-PSBarActivity.

    .EXAMPLE
        Remove-PSBarActivity -Id $id

        Asks for confirmation, then removes the activity.

    .EXAMPLE
        Get-PSBarActivity -To '2026-01-01' | Remove-PSBarActivity -WhatIf

        Shows which activities that ended before 2026 would be removed.

    .NOTES
        Role:     Manager.
        Runs on:  The central host.
        Changes:  Deletes an Activity row from the central database.

    .LINK
        about_PSBar
    #>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
    param (
        [Parameter(Mandatory = $true, ValueFromPipelineByPropertyName = $true)]
        [guid]$Id
    )

    begin {
        Assert-PSBarHostRole -HostRole Central -Reason 'The activity calendar is managed centrally.'
        Assert-PSBarPermission -Role Manager
    }

    process {
        $activityId = $Id.ToString()
        $activity = Get-PSBarActivity -Id $activityId
        if ($null -eq $activity) {
            Write-Error -Message "Activity $activityId does not exist." -Category ObjectNotFound -TargetObject $activityId
            return
        }

        if (-not $PSCmdlet.ShouldProcess("$($activity.Name) ($($activity.StartUtc) - $($activity.EndUtc))", 'Remove activity')) {
            return
        }

        try {
            $null = Invoke-PSBarQuery -As NonQuery -Query 'DELETE FROM Activity WHERE Id = @Id;' -SqlParameters @{ Id = $activityId }
        }
        catch {
            Write-Error -Message "Could not remove activity '$($activity.Name)': $($_.Exception.Message)" -Category WriteError -TargetObject $activityId
            return
        }
        Write-PSBarLog -Message "Removed activity '$($activity.Name)' ($activityId)." -Level Info
    }
}
