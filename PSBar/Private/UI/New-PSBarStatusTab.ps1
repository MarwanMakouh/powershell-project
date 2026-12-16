function New-PSBarStatusTab {
    <#
    .SYNOPSIS
        Builds the tab 'Status' of the dashboard: the status of every host, synchronization and drift.

    .DESCRIPTION
        On the central host, for the Admin role:

          - the output of Test-PSBarEndpoint -IncludeCentral in a table:
            HostName, Status, the PSBar version, LastSyncUtc in local time,
            DriftCount when the property exists (version 1.2.0), and the
            Issues joined to one text
          - every row coloured by its status (Get-PSBarStatusColor): green
            Healthy, orange Warning, red Unreachable
          - Synchroniseren nu: Sync-PSBarData in the background, the status
            bar says "Bezig met synchroniseren...", afterwards a summary per
            bar location and the table is read again (Invoke-PSBarUiSync)
          - Drift controleren, only when Test-PSBarConfiguration exists:
            the drift in a separate window with a button Herstellen
            (Invoke-PSBarUiDriftCheck, Show-PSBarDriftDialog)
          - every 60 seconds the table is read again, unless the check box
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

    # The key figures; Show-PSBarStatusGrid fills them.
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

    # --- The table -----------------------------------------------------------------------------
    $grid = New-Object -TypeName System.Windows.Forms.DataGridView
    $grid.Name          = 'StatusGrid'
    $grid.Dock          = [System.Windows.Forms.DockStyle]::Fill
    $grid.ReadOnly      = $true
    $grid.MultiSelect   = $false
    $grid.SelectionMode = [System.Windows.Forms.DataGridViewSelectionMode]::FullRowSelect
    Set-PSBarUiGridStyle -Grid $grid -FontSize 12 -RowHeight 34
    # The issues can be long: they wrap, and the row grows with them.
    $grid.DefaultCellStyle.WrapMode = [System.Windows.Forms.DataGridViewTriState]::True
    $grid.AutoSizeRowsMode = [System.Windows.Forms.DataGridViewAutoSizeRowsMode]::AllCells
    Add-PSBarUiGridColumn -Grid $grid -Name 'HostName'   -Header 'Host'         -Weight 14 -MinimumWidth 130
    Add-PSBarUiGridColumn -Grid $grid -Name 'Status'     -Header 'Status'       -Weight 10 -MinimumWidth 100
    Add-PSBarUiGridColumn -Grid $grid -Name 'Version'    -Header 'PSBar'        -Weight 7  -MinimumWidth 70
    Add-PSBarUiGridColumn -Grid $grid -Name 'LastSync'   -Header 'Laatste sync' -Weight 13 -MinimumWidth 140
    Add-PSBarUiGridColumn -Grid $grid -Name 'DriftCount' -Header 'Drift'        -Weight 6  -MinimumWidth 60 -Numeric
    Add-PSBarUiGridColumn -Grid $grid -Name 'Issues'     -Header 'Meldingen'    -Weight 50 -MinimumWidth 250
    $grid.Columns['DriftCount'].Visible = $false
    $grid.Tag   = $state
    $state.Grid = $grid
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

    # Read once the window is shown, then start the timer; stop it when the window closes.
    $Form.Add_Shown({
            param ($window)
            $found = $window.Controls.Find('StatusGrid', $true)
            if ($found.Count -gt 0) {
                $tabState = $found[0].Tag
                Import-PSBarStatusGrid -State $tabState
                $tabState.Timer.Enabled = $tabState.AutoRefresh.Checked
            }
        })
    $Form.Add_FormClosed({
            param ($window)
            $found = $window.Controls.Find('StatusGrid', $true)
            if ($found.Count -gt 0) {
                $found[0].Tag.Timer.Stop()
                $found[0].Tag.Timer.Dispose()
            }
        })

    $state.Summary = $summary
    # The control added last docks first: the figures at the top, the
    # buttons below them, and the grid fills the rest.
    $page.Controls.Add($grid)
    $page.Controls.Add($bar)
    $page.Controls.Add($summary)
    $grid.BringToFront()
    $page
}
