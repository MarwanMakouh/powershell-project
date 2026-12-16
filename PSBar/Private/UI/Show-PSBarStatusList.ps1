function Show-PSBarStatusList {
    <#
    .SYNOPSIS
        Shows the results of Test-PSBarEndpoint as a list of host cards on the tab Status.

    .DESCRIPTION
        Replaces the cards of the list with new ones:

          - Get-PSBarStatusCard decides what each card shows and in which
            order (the problems first); with the filter Problemen chosen,
            the Healthy hosts are left out
          - New-PSBarStatusCardControl makes each card, as wide as the list
          - without any card a grey line says why: no hosts with problems,
            or no status read yet

        The summary bar always counts every host, also the filtered ones.
        Reads nothing itself; Import-PSBarStatusGrid does that.

    .PARAMETER State
        The hashtable of the tab Status (see New-PSBarStatusTab), with
        Results, List, Filter and Summary.

    .EXAMPLE
        Show-PSBarStatusList -State $page.Tag
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [hashtable]$State
    )

    $results = @($State.Results)
    $problemsOnly = ($null -ne $State['Filter']) -and ([string]$State.Filter.Tag['Selected'] -eq 'Problemen')
    $cards = @(Get-PSBarStatusCard -Result $results -ProblemsOnly:$problemsOnly)

    $list = $State.List
    $list.SuspendLayout()
    try {
        foreach ($old in @($list.Controls)) {
            $list.Controls.Remove($old)
            $old.Dispose()
        }
        $width = [Math]::Max(300, $list.ClientSize.Width - 24)
        foreach ($card in $cards) {
            $control = New-PSBarStatusCardControl -Card $card
            $control.Width = $width
            $list.Controls.Add($control)
        }
        if ($cards.Count -eq 0) {
            $empty = New-Object -TypeName System.Windows.Forms.Label
            $empty.Name      = 'StatusListEmpty'
            $empty.AutoSize  = $true
            $empty.Font      = New-Object -TypeName System.Drawing.Font -ArgumentList (Get-PSBarUiTheme).FontName, 10
            $empty.ForeColor = Get-PSBarUiColor -Name MutedText
            $empty.Text      = 'Nog geen status gelezen. Klik op Vernieuwen.'
            if ($results.Count -gt 0) { $empty.Text = 'Geen hosts met problemen.' }
            $list.Controls.Add($empty)
        }
    }
    finally {
        $list.ResumeLayout()
    }

    if ($null -ne $State['Summary']) {
        Set-PSBarUiSummary -Bar $State.Summary -Value (Get-PSBarStatusSummary -Result $results)
    }
}
