function Format-PSBarUiSyncSummary {
    <#
    .SYNOPSIS
        Turns the results of Sync-PSBarData into a short text, one line per bar location.

    .DESCRIPTION
        A pure function for the button Synchroniseren nu of the tab Status.
        Per PSBar.SyncResult one line:

          PSBAR-CAFE: Synced, 3 telling(en), 1 levering(en)
          PSBAR-AFD1: Unreachable - <message>

        Rejected rows are mentioned; a message is added when the status is
        not Synced or NothingToSync. Without results: 'Geen verbruikspunten
        gesynchroniseerd.'

    .PARAMETER Result
        The PSBar.SyncResult objects of Sync-PSBarData.

    .EXAMPLE
        Format-PSBarUiSyncSummary -Result (Sync-PSBarData -Confirm:$false)
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [AllowNull()]
        [object[]]$Result
    )

    $lines = foreach ($item in @($Result)) {
        if ($null -eq $item) { continue }
        $text = '{0}: {1}' -f [string]$item.HostName, [string]$item.Status
        if (@('Synced', 'NothingToSync') -contains [string]$item.Status) {
            $text += ', {0} telling(en), {1} levering(en)' -f [int]$item.CountsPulled, [int]$item.DeliveriesPulled
            if ([int]$item.RowsRejected -gt 0) { $text += ", $([int]$item.RowsRejected) regel(s) geweigerd" }
        }
        elseif (-not [string]::IsNullOrWhiteSpace([string]$item.Message)) {
            $text += " - $([string]$item.Message)"
        }
        $text
    }
    $lines = @($lines)
    if ($lines.Count -eq 0) { return 'Geen verbruikspunten gesynchroniseerd.' }
    $lines -join [Environment]::NewLine
}
