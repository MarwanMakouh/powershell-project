function Import-PSBarStatusGrid {
    <#
    .SYNOPSIS
        Reads the status of every host for the tab Status, in the background.

    .DESCRIPTION
        Runs Test-PSBarEndpoint -IncludeCentral in a separate runspace
        (Invoke-PSBarUiBackground): it contacts every bar location and can
        take a while. While it runs, State.Busy is set (so the timer of the
        tab does not start a second read) and Vernieuwen is disabled.

        Afterwards, on the UI thread: the results are kept in the state of
        the tab and shown with Show-PSBarStatusList. A host that does not
        answer is a result with status Unreachable, not an error. Only when
        there is no result at all is the error shown.

    .PARAMETER State
        The hashtable of the tab Status (see New-PSBarStatusTab).

    .EXAMPLE
        Import-PSBarStatusGrid -State $page.Tag
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [hashtable]$State
    )

    if ($State.Busy) { return }
    $State.Busy = $true
    Set-PSBarUiLastAction -Form $State.Form -Text 'Bezig met de status ophalen...'
    # The first time a skeleton of cards; the automatic refresh keeps the cards in view.
    if ($null -ne $State['Loading']) { Set-PSBarUiLoading -Target $State.Loading -Loading $true -KeepData:(@($State.Results).Count -gt 0) }
    Invoke-PSBarUiBackground -Context $State -ScriptBlock {
        Test-PSBarEndpoint -IncludeCentral -WarningAction SilentlyContinue
    } -OnComplete {
        param ($Result, $ErrorRecord, $Context)
        $Context.Busy = $false
        if ($null -ne $Context['Loading']) { Set-PSBarUiLoading -Target $Context.Loading -Loading $false }
        $results = @($Result | Where-Object { $null -ne $_ })
        if (($results.Count -eq 0) -and ($null -ne $ErrorRecord)) {
            Show-PSBarUiError -ErrorRecord $ErrorRecord -Action 'De status ophalen' -Form $Context.Form
            return
        }
        $Context.Results = $results
        Show-PSBarStatusList -State $Context
        Set-PSBarUiLastAction -Form $Context.Form -Text "Status vernieuwd ($($results.Count) host(s))"
    }
}
