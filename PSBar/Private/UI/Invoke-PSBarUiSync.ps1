function Invoke-PSBarUiSync {
    <#
    .SYNOPSIS
        Synchronizes every bar location from the tab Status, in the background.

    .DESCRIPTION
        What the button Synchroniseren nu does:

          1. the status bar says "Bezig met synchroniseren...", the button is
             disabled and State.Busy is set, so the timer does not read the
             status in between
          2. Sync-PSBarData runs in a separate runspace
             (Invoke-PSBarUiBackground); the window keeps responding. A bar
             location that is off does not stop the others: it gets the
             status Unreachable in the results
          3. afterwards a summary per bar location (Format-PSBarUiSyncSummary)
             and the table is read again (Import-PSBarStatusGrid)

        Only when there are no results at all is the error shown.

    .PARAMETER State
        The hashtable of the tab Status (see New-PSBarStatusTab).

    .EXAMPLE
        Invoke-PSBarUiSync -State $page.Tag
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [hashtable]$State
    )

    if ($State.Busy) {
        Show-PSBarUiMessage -Icon Information -Owner $State.Form -Text 'Er loopt al een actie. Wacht tot ze klaar is en probeer het dan opnieuw.'
        return
    }
    $State.Busy = $true
    Set-PSBarUiLastAction -Form $State.Form -Text 'Bezig met synchroniseren...'
    Invoke-PSBarUiBackground -Control $State.SyncButton -Form $State.Form -Context $State -ScriptBlock {
        Sync-PSBarData -Confirm:$false -WarningAction SilentlyContinue
    } -OnComplete {
        param ($Result, $ErrorRecord, $Context)
        $Context.Busy = $false
        $results = @($Result | Where-Object { ($null -ne $_) -and ($null -ne $_.PSObject.Properties['HostName']) })
        if (($results.Count -eq 0) -and ($null -ne $ErrorRecord)) {
            Show-PSBarUiError -ErrorRecord $ErrorRecord -Action 'Synchroniseren' -Form $Context.Form
            return
        }
        $summary = Format-PSBarUiSyncSummary -Result $results
        Set-PSBarUiLastAction -Form $Context.Form -Text 'Synchronisatie klaar'
        Show-PSBarUiMessage -Icon Information -Owner $Context.Form -Text "Synchronisatie klaar:$([Environment]::NewLine)$([Environment]::NewLine)$summary"
        Import-PSBarStatusGrid -State $Context
    }
}
