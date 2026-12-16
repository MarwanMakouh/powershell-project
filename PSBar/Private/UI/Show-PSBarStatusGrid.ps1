function Show-PSBarStatusGrid {
    <#
    .SYNOPSIS
        Shows the results of Test-PSBarEndpoint in the table of the tab Status.

    .DESCRIPTION
        One row per host, with its colour from Get-PSBarStatusColor:

          Host          HostName
          Status        Healthy, Warning or Unreachable
          PSBar         PSBarVersion when the result has it, otherwise
                        InstalledVersion
          Laatste sync  LastSyncUtc in the local time of this computer
                        (ConvertTo-PSBarUiLocalTime)
          Drift         DriftCount, a column that is only visible when the
                        results have it (version 1.2.0)
          Meldingen     the Issues, joined with ' | '

        Reads nothing itself; Import-PSBarStatusGrid does that.

    .PARAMETER State
        The hashtable of the tab Status (see New-PSBarStatusTab).

    .EXAMPLE
        Show-PSBarStatusGrid -State $page.Tag
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [hashtable]$State
    )

    $results = @($State.Results)
    $first = $results | Select-Object -First 1
    $hasDrift = ($null -ne $first) -and ($null -ne $first.PSObject.Properties['DriftCount'])

    $grid = $State.Grid
    $grid.Columns['DriftCount'].Visible = $hasDrift
    $grid.SuspendLayout()
    try {
        $grid.Rows.Clear()
        foreach ($result in $results) {
            $version = [string]$result.InstalledVersion
            if ($null -ne $result.PSObject.Properties['PSBarVersion']) { $version = [string]$result.PSBarVersion }
            $drift = ''
            if ($hasDrift -and ($null -ne $result.DriftCount)) { $drift = [string]$result.DriftCount }
            $issues = (@($result.Issues) | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) }) -join ' | '

            $index = $grid.Rows.Add([string]$result.HostName, [string]$result.Status, $version,
                                    (ConvertTo-PSBarUiLocalTime -Value $result.LastSyncUtc), $drift, $issues)
            $colour = Get-PSBarStatusColor -Status ([string]$result.Status)
            if ($colour -ne '') { Set-PSBarUiRowColor -Row $grid.Rows[$index] -Color $colour }
        }
        # No row selected after loading: a selection would hide the colour of a row.
        $grid.ClearSelection()
        if ($null -ne $State['Summary']) {
            Set-PSBarUiSummary -Bar $State.Summary -Value (Get-PSBarStatusSummary -Result $results)
        }
    }
    finally {
        $grid.ResumeLayout()
    }
}
