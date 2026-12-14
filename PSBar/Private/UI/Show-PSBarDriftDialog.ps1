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

    $font = New-Object -TypeName System.Drawing.Font -ArgumentList 'Segoe UI', 11
    $dialog = New-Object -TypeName System.Windows.Forms.Form
    $dialog.Name          = 'PSBarDriftDialog'
    $dialog.Text          = 'Drift van de verbruikspunten'
    $dialog.Font          = $font
    $dialog.ClientSize    = New-Object -TypeName System.Drawing.Size -ArgumentList 900, 420
    $dialog.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterParent
    $dialog.ShowInTaskbar = $false

    $grid = New-Object -TypeName System.Windows.Forms.DataGridView
    $grid.Name                  = 'DriftGrid'
    $grid.Dock                  = [System.Windows.Forms.DockStyle]::Fill
    $grid.ReadOnly              = $true
    $grid.AllowUserToAddRows    = $false
    $grid.AllowUserToDeleteRows = $false
    $grid.RowHeadersVisible     = $false
    $grid.AutoSizeColumnsMode   = [System.Windows.Forms.DataGridViewAutoSizeColumnsMode]::Fill
    foreach ($definition in @(
            @{ Name = 'HostName'; Header = 'Host' }, @{ Name = 'Resource'; Header = 'Resource' },
            @{ Name = 'Severity'; Header = 'Ernst' }, @{ Name = 'Expected'; Header = 'Verwacht' },
            @{ Name = 'Actual'; Header = 'Gevonden' }, @{ Name = 'Message'; Header = 'Melding' })) {
        $column = New-Object -TypeName System.Windows.Forms.DataGridViewTextBoxColumn
        $column.Name       = $definition.Name
        $column.HeaderText = $definition.Header
        $null = $grid.Columns.Add($column)
    }
    foreach ($item in $Drift) {
        $null = $grid.Rows.Add([string]$item.HostName, [string]$item.Resource, [string]$item.Severity,
                               [string]$item.Expected, [string]$item.Actual, [string]$item.Message)
    }

    # Only hosts with real drift can be repaired.
    $repairHosts = @($Drift | Where-Object { $_.InDesiredState -eq $false } | ForEach-Object { [string]$_.HostName } | Sort-Object -Unique)

    $buttons = New-Object -TypeName System.Windows.Forms.FlowLayoutPanel
    $buttons.Dock          = [System.Windows.Forms.DockStyle]::Bottom
    $buttons.AutoSize      = $true
    $buttons.FlowDirection = [System.Windows.Forms.FlowDirection]::RightToLeft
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
