function Show-PSBarDriftDialog {
    <#
    .SYNOPSIS
        Shows the drift of the bar locations in a separate window, with a button Herstellen.

    .DESCRIPTION
        A window of the tab Status with one row per result of
        Test-PSBarConfiguration that is not in order: Host, Resource,
        Ernst (Severity), Verwacht (Expected), Gevonden (Actual) and the
        message (for example of a host that was not reachable).

        Herstellen asks for confirmation first, with the hosts it will
        repair, and then calls Repair-PSBarEndpoint for the hosts with real
        drift (InDesiredState $false), in the background
        (Repair-PSBarUiEndpoint). Hosts that could not be checked are shown,
        but not repaired. Sluiten closes the window.

        Waits until the window is closed.

    .PARAMETER Drift
        The PSBar.Drift objects that are not in order.

    .PARAMETER Owner
        The dashboard window: the drift window opens in front of it, and
        the status bar of the dashboard shows the repair.

    .EXAMPLE
        Show-PSBarDriftDialog -Drift $problems -Owner $form
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [object[]]$Drift,

        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$Owner
    )

    $font = New-Object -TypeName System.Drawing.Font -ArgumentList (Get-PSBarUiTheme).FontName, 11
    $dialog = New-Object -TypeName System.Windows.Forms.Form
    $dialog.Name          = 'PSBarDriftDialog'
    $dialog.Text          = 'Drift van de verbruikspunten'
    $dialog.Font          = $font
    $dialog.ClientSize    = New-Object -TypeName System.Drawing.Size -ArgumentList 900, 420
    $dialog.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterParent
    $dialog.ShowInTaskbar = $false
    $dialog.BackColor     = Get-PSBarUiColor -Name Surface
    $dialog.ForeColor     = Get-PSBarUiColor -Name Text
    $dialog.Padding       = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 12

    $grid = New-Object -TypeName System.Windows.Forms.DataGridView
    $grid.Name          = 'DriftGrid'
    $grid.Dock          = [System.Windows.Forms.DockStyle]::Fill
    $grid.ReadOnly      = $true
    $grid.SelectionMode = [System.Windows.Forms.DataGridViewSelectionMode]::FullRowSelect
    Set-PSBarUiGridStyle -Grid $grid -FontSize 11 -RowHeight 30
    $grid.DefaultCellStyle.WrapMode = [System.Windows.Forms.DataGridViewTriState]::True
    $grid.AutoSizeRowsMode = [System.Windows.Forms.DataGridViewAutoSizeRowsMode]::AllCells
    Add-PSBarUiGridColumn -Grid $grid -Name 'HostName' -Header 'Host'     -Weight 13 -MinimumWidth 110
    Add-PSBarUiGridColumn -Grid $grid -Name 'Resource' -Header 'Resource' -Weight 15 -MinimumWidth 120
    Add-PSBarUiGridColumn -Grid $grid -Name 'Severity' -Header 'Ernst'    -Weight 9  -MinimumWidth 80
    Add-PSBarUiGridColumn -Grid $grid -Name 'Expected' -Header 'Verwacht' -Weight 21 -MinimumWidth 140
    Add-PSBarUiGridColumn -Grid $grid -Name 'Actual'   -Header 'Gevonden' -Weight 21 -MinimumWidth 140
    Add-PSBarUiGridColumn -Grid $grid -Name 'Message'  -Header 'Melding'  -Weight 21 -MinimumWidth 140
    foreach ($item in $Drift) {
        $index = $grid.Rows.Add([string]$item.HostName, [string]$item.Resource, [string]$item.Severity,
                                [string]$item.Expected, [string]$item.Actual, [string]$item.Message)
        # Critical red, Warning orange, not checked grey: the same colours as the tab Status.
        $colour = switch ([string]$item.Severity) { 'Critical' { 'Danger' } 'Warning' { 'Warning' } default { 'Neutral' } }
        if ($item.InDesiredState -ne $false) { $colour = 'Neutral' }
        Set-PSBarUiRowColor -Row $grid.Rows[$index] -Color $colour
    }
    $grid.ClearSelection()

    # Only hosts with real drift can be repaired.
    $repairHosts = @($Drift | Where-Object { $_.InDesiredState -eq $false } | ForEach-Object { [string]$_.HostName } | Sort-Object -Unique)

    $buttons = New-Object -TypeName System.Windows.Forms.FlowLayoutPanel
    $buttons.Dock          = [System.Windows.Forms.DockStyle]::Bottom
    $buttons.AutoSize      = $true
    $buttons.FlowDirection = [System.Windows.Forms.FlowDirection]::RightToLeft
    $buttons.Padding       = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 0, 12, 0, 0
    $close = New-Object -TypeName System.Windows.Forms.Button
    $close.Text         = 'Sluiten'
    $close.AutoSize     = $true
    $close.MinimumSize  = New-Object -TypeName System.Drawing.Size -ArgumentList 120, 40
    $close.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $repair = New-Object -TypeName System.Windows.Forms.Button
    $repair.Name        = 'DriftRepair'
    $repair.Text        = 'Herstellen'
    $repair.AutoSize    = $true
    $repair.MinimumSize = New-Object -TypeName System.Drawing.Size -ArgumentList 120, 40
    $repair.Enabled     = ($repairHosts.Count -gt 0)
    $repair.Tag         = @{ Dialog = $dialog; Owner = $Owner; Hosts = $repairHosts; Button = $repair }
    $repair.Add_Click({
            param ($source)
            Repair-PSBarUiEndpoint -Context $source.Tag
        })
    Set-PSBarUiButtonStyle -Button $close
    Set-PSBarUiButtonStyle -Button $repair -Kind Primary
    $buttons.Controls.Add($close)
    $buttons.Controls.Add($repair)
    $dialog.CancelButton = $close

    $dialog.Controls.Add($grid)
    $dialog.Controls.Add($buttons)
    $grid.BringToFront()

    try {
        $null = $dialog.ShowDialog($Owner)
    }
    finally {
        $dialog.Dispose()
    }
}
