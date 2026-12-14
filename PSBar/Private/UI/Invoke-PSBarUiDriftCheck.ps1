function Invoke-PSBarUiDriftCheck {
    <#
    .SYNOPSIS
        Checks the drift of every bar location from the tab Status, in the background.

    .DESCRIPTION
        What the button Drift controleren does: Test-PSBarConfiguration in a
        separate runspace (Invoke-PSBarUiBackground), then the hosts that
        are not in their desired state, or could not be checked, in a
        separate window (Show-PSBarDriftDialog) with a button Herstellen.
        When every host is in order, a message says so.

        Only offered when Test-PSBarConfiguration exists (drift detection,
        version 1.2.0); otherwise the button is hidden.

    .PARAMETER State
        The hashtable of the tab Status (see New-PSBarStatusTab).

    .EXAMPLE
        Invoke-PSBarUiDriftCheck -State $page.Tag
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [hashtable]$State
    )

    Set-PSBarUiLastAction -Form $State.Form -Text 'Bezig met drift controleren...'
    Invoke-PSBarUiBackground -Control $State.DriftButton -Form $State.Form -Context $State -ScriptBlock {
        Test-PSBarConfiguration -WarningAction SilentlyContinue
    } -OnComplete {
        param ($Result, $ErrorRecord, $Context)
        $results = @($Result | Where-Object { ($null -ne $_) -and ($null -ne $_.PSObject.Properties['HostName']) })
        if (($results.Count -eq 0) -and ($null -ne $ErrorRecord)) {
            Show-PSBarUiError -ErrorRecord $ErrorRecord -Action 'Drift controleren' -Form $Context.Form
            return
        }
        # In order: InDesiredState $true. Drift: $false. Not checked or unreachable: $null.
        $problems = @($results | Where-Object { $_.InDesiredState -ne $true })
        Set-PSBarUiLastAction -Form $Context.Form -Text "Drift gecontroleerd ($($problems.Count) afwijking(en))"
        if ($problems.Count -eq 0) {
            Show-PSBarUiMessage -Icon Information -Owner $Context.Form -Text 'Elk verbruikspunt is in zijn gewenste toestand: geen drift.'
            return
        }
        Show-PSBarDriftDialog -Drift $problems -Owner $Context.Form
        Import-PSBarStatusGrid -State $Context
    }
}
