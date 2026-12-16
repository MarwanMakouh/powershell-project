function New-PSBarStatusTab {
    <#
    .SYNOPSIS
        Builds the tab 'Status' of the dashboard: the status of every host, synchronization and drift.

    .DESCRIPTION
        On the central host, for the Admin role:

          - the key figures: how many hosts, and how many are Healthy,
            Warning and Unreachable
          - the output of Test-PSBarEndpoint -IncludeCentral as a list of
            white cards, one per host, the problems first (version 1.5.0,
            Show-PSBarStatusList): the host and its status, the PSBar
            version, LastSyncUtc in local time, the drift, and the issues
            in red (Unreachable) or orange (Warning)
          - filter buttons Alle and Problemen: Problemen hides the Healthy
            hosts
          - Synchroniseren nu: Sync-PSBarData in the background, the status
            bar says "Bezig met synchroniseren...", afterwards a summary per
            bar location and the list is read again (Invoke-PSBarUiSync)
          - Drift controleren, only when Test-PSBarConfiguration exists:
            the drift in a separate window with a button Herstellen
            (Invoke-PSBarUiDriftCheck, Show-PSBarDriftDialog)
          - every 60 seconds the list is read again, unless the check box
            Elke 60 seconden vernieuwen is cleared

        Test-PSBarEndpoint contacts every host through remoting and can take
        a while, so it always runs in the background
        (Import-PSBarStatusGrid). A new read does not start while one is
        still running (State.Busy).

    .PARAMETER Form
        The dashboard window.

    .EXAMPLE
        $page = New-PSBarStatusTab -Form $form
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Only creates controls in memory; nothing outside the process changes.')]
    [CmdletBinding()]
    [OutputType([System.Object])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$Form
    )

    $font = New-Object -TypeName System.Drawing.Font -ArgumentList (Get-PSBarUiTheme).FontName, 12
    $page = New-PSBarUiTabPage -Name 'Status' -Title 'Status' -Subtitle "Centrale host en verbruikspunten $([char]0x203A) uit Test-PSBarEndpoint"

    # The key figures; Show-PSBarStatusList fills them.
    $summary = New-PSBarUiSummaryBar -Item @(
        @{ Name = 'Hosts';       Label = 'Hosts';       Dot = 'DotBlue' }
        @{ Name = 'Healthy';     Label = 'Healthy';     Dot = 'DotGreen' }
        @{ Name = 'Warning';     Label = 'Warning';     Dot = 'DotAmber' }
        @{ Name = 'Unreachable'; Label = 'Unreachable'; Dot = 'DotRed' }
    )
    $state = @{ Form = $Form; Results = @(); Busy = $false }

    # --- Buttons -------------------------------------------------------------------------------
    $bar = New-Object -TypeName System.Windows.Forms.FlowLayoutPanel
    $bar.Name     = 'StatusBar'
    $bar.Dock     = [System.Windows.Forms.DockStyle]::Top
    $bar.AutoSize = $true
    $bar.Font     = $font
    $bar.Padding  = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 0, 0, 0, 8

    $buttonSpecs = @(
        @{ Key = 'RefreshButton'; Name = 'StatusRefresh'; Text = 'Vernieuwen' }
        @{ Key = 'SyncButton';    Name = 'StatusSync';    Text = 'Synchroniseren nu' }
        @{ Key = 'DriftButton';   Name = 'StatusDrift';   Text = 'Drift controleren' }
    )
    foreach ($spec in $buttonSpecs) {
        $button = New-Object -TypeName System.Windows.Forms.Button
        $button.Name        = $spec.Name
        $button.Text        = $spec.Text
        $button.AutoSize    = $true
        $button.MinimumSize = New-Object -TypeName System.Drawing.Size -ArgumentList 150, 40
        $button.Tag         = $state
        $button.Margin      = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 0, 0, 10, 0
        # Synchroniseren is the main action of this tab: blue. The others white.
        if ($spec.Key -eq 'SyncButton') { Set-PSBarUiButtonStyle -Button $button -Kind Primary }
        else { Set-PSBarUiButtonStyle -Button $button }
        $bar.Controls.Add($button)
        $state[$spec.Key] = $button
    }
    # Drift detection is version 1.2.0: without it, no button.
    $state.DriftButton.Visible = ($null -ne (Get-Command -Name Test-PSBarConfiguration -ErrorAction SilentlyContinue))
    $state.RefreshButton.Add_Click({ param ($source) Import-PSBarStatusGrid -State $source.Tag })
    $state.SyncButton.Add_Click({ param ($source) Invoke-PSBarUiSync -State $source.Tag })
    $state.DriftButton.Add_Click({ param ($source) Invoke-PSBarUiDriftCheck -State $source.Tag })

    $auto = New-Object -TypeName System.Windows.Forms.CheckBox
    $auto.Name     = 'StatusAutoRefresh'
    $auto.Text     = 'Elke 60 seconden vernieuwen'
    $auto.AutoSize = $true
    $auto.Checked  = $true
    $auto.Padding  = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 12, 6, 0, 0
    $auto.Tag      = $state
    $bar.Controls.Add($auto)
    $state.AutoRefresh = $auto

    # --- Alle or Problemen ----------------------------------------------------------------------
    $filter = New-PSBarUiSegment -Name 'StatusFilter' -Option 'Alle', 'Problemen' -Context $state -OnChange {
        param ($tabState)
        Show-PSBarStatusList -State $tabState
    }
    $bar.Controls.Add($filter)
    $bar.Controls.SetChildIndex($filter, $bar.Controls.IndexOf($auto))
    $state.Filter = $filter

    # --- The list of hosts ------------------------------------------------------------------------
    # A card per host, one below the other; a scroll bar when they do not fit.
    $list = New-Object -TypeName System.Windows.Forms.FlowLayoutPanel
    $list.Name          = 'StatusList'
    $list.Dock          = [System.Windows.Forms.DockStyle]::Fill
    $list.FlowDirection = [System.Windows.Forms.FlowDirection]::TopDown
    $list.WrapContents  = $false
    $list.AutoScroll    = $true
    $list.BackColor     = Get-PSBarUiColor -Name Background
    $list.Tag           = $state
    # The cards follow the width of the list.
    $list.Add_Resize({
            param ($source)
            $width = [Math]::Max(300, $source.ClientSize.Width - 24)
            foreach ($card in $source.Controls) {
                if ($card -is [System.Windows.Forms.Panel]) { $card.Width = $width }
            }
        })
    $state.List = $list
    $page.Tag   = $state

    # --- Every 60 seconds ------------------------------------------------------------------------
    $timer = New-Object -TypeName System.Windows.Forms.Timer
    $timer.Interval = 60000
    $timer.Tag      = $state
    $timer.Add_Tick({
            param ($source)
            $running = $source.Tag
            if ($running.AutoRefresh.Checked -and -not $running.Busy) { Import-PSBarStatusGrid -State $running }
        })
    $state.Timer = $timer
    $auto.Add_CheckedChanged({
            param ($source)
            $source.Tag.Timer.Enabled = $source.Checked
        })

    # Read the first time the tab is visible (Invoke-PSBarUiTabFirstShow),
    # then start the timer; stop it when the window closes.
    $state.OnFirstShow = {
        param ($tabState)
        Import-PSBarStatusGrid -State $tabState
        $tabState.Timer.Enabled = $tabState.AutoRefresh.Checked
    }
    $Form.Add_FormClosed({
            param ($window)
            $found = $window.Controls.Find('StatusList', $true)
            if ($found.Count -gt 0) {
                $found[0].Tag.Timer.Stop()
                $found[0].Tag.Timer.Dispose()
            }
        })

    $state.Summary = $summary
    # While the status is read the first time: grey cards in the place of the list.
    $skeleton = New-PSBarUiSkeleton -Name 'StatusSkeleton' -Kind Cards
    $state.Loading = @{ Data = $list; Skeleton = $skeleton; Summary = $summary; Buttons = $bar }

    # The control added last docks first: the figures at the top, the
    # buttons below them, and the list (or its skeleton) fills the rest.
    # Both Fill controls must come last in the docking order (index 0 and 1).
    $page.Controls.Add($list)
    $page.Controls.Add($skeleton)
    $page.Controls.Add($bar)
    $page.Controls.Add($summary)
    $page.Controls.SetChildIndex($skeleton, 0)
    $page.Controls.SetChildIndex($list, 0)
    $page
}
