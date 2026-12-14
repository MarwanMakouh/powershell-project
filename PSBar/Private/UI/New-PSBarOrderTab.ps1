function New-PSBarOrderTab {
    <#
    .SYNOPSIS
        Builds the tab 'Bestellen' of the dashboard: the order proposal, its export and its mail.

    .DESCRIPTION
        On the central host, for the Manager role:

          - drop-down lists Leverancier and Locatie, each with the option
            Alle (Select-PSBarOrderLine)
          - the order proposal in a table, with the column Activiteiten
            when the lines have PlannedActivities (version 1.1.0)
          - Vernieuwen fetches the proposal with Get-PSBarOrderProposal in a
            separate runspace (Invoke-PSBarUiBackground): it reads the
            consumption and forecast of every product and can take a while.
            The warnings (products never counted, products without a
            supplier) are shown under the table
          - Exporteren naar Excel asks a folder (FolderBrowserDialog), calls
            Export-PSBarOrderProposal and opens the folder
          - Mailen naar verantwoordelijke shows to whom it goes, and after
            Ja calls Send-PSBarOrderProposal

        Export and mail use the lines that are visible, so the lists also
        choose what is sent. The proposal is fetched when the window is
        shown, and the lists only filter what was fetched.

    .PARAMETER Form
        The dashboard window.

    .EXAMPLE
        $page = New-PSBarOrderTab -Form $form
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

    $font = New-Object -TypeName System.Drawing.Font -ArgumentList 'Segoe UI', 12
    $page = New-PSBarUiTabPage -Name 'Order' -Title 'Bestellen'
    $state = @{ Form = $Form; Lines = @(); Warnings = @(); Filling = $false }

    # --- Filters and buttons --------------------------------------------------------------------
    $bar = New-Object -TypeName System.Windows.Forms.FlowLayoutPanel
    $bar.Name     = 'OrderBar'
    $bar.Dock     = [System.Windows.Forms.DockStyle]::Top
    $bar.AutoSize = $true
    $bar.Font     = $font
    $bar.Padding  = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 0, 0, 0, 8

    foreach ($spec in @(@{ Key = 'SupplierBox'; Name = 'OrderSupplier'; Label = 'Leverancier' }, @{ Key = 'LocationBox'; Name = 'OrderLocation'; Label = 'Locatie' })) {
        $label = New-Object -TypeName System.Windows.Forms.Label
        $label.Text     = $spec.Label
        $label.AutoSize = $true
        $label.Padding  = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 0, 8, 0, 0
        $box = New-Object -TypeName System.Windows.Forms.ComboBox
        $box.Name          = $spec.Name
        $box.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
        $box.Width         = 220
        $box.Tag           = $state
        $null = $box.Items.Add('Alle')
        $box.SelectedIndex = 0
        $box.Add_SelectedIndexChanged({
                param ($source)
                if (-not $source.Tag.Filling) { Show-PSBarOrderGrid -State $source.Tag }
            })
        $bar.Controls.Add($label)
        $bar.Controls.Add($box)
        $state[$spec.Key] = $box
    }

    $buttonSpecs = @(
        @{ Key = 'RefreshButton'; Name = 'OrderRefresh'; Text = 'Vernieuwen' }
        @{ Key = 'ExportButton';  Name = 'OrderExport';  Text = 'Exporteren naar Excel' }
        @{ Key = 'MailButton';    Name = 'OrderMail';    Text = 'Mailen naar verantwoordelijke' }
    )
    foreach ($spec in $buttonSpecs) {
        $button = New-Object -TypeName System.Windows.Forms.Button
        $button.Name        = $spec.Name
        $button.Text        = $spec.Text
        $button.AutoSize    = $true
        $button.MinimumSize = New-Object -TypeName System.Drawing.Size -ArgumentList 140, 40
        $button.Tag         = $state
        $bar.Controls.Add($button)
        $state[$spec.Key] = $button
    }
    $state.RefreshButton.Add_Click({ param ($source) Import-PSBarOrderGrid -State $source.Tag })
    $state.ExportButton.Add_Click({ param ($source) Export-PSBarUiOrder -State $source.Tag })
    $state.MailButton.Add_Click({ param ($source) Send-PSBarUiOrder -State $source.Tag })

    # --- The table and the warnings -------------------------------------------------------------
    $grid = New-Object -TypeName System.Windows.Forms.DataGridView
    $grid.Name                  = 'OrderGrid'
    $grid.Dock                  = [System.Windows.Forms.DockStyle]::Fill
    $grid.Font                  = $font
    $grid.ReadOnly              = $true
    $grid.AllowUserToAddRows    = $false
    $grid.AllowUserToDeleteRows = $false
    $grid.RowHeadersVisible     = $false
    $grid.SelectionMode         = [System.Windows.Forms.DataGridViewSelectionMode]::FullRowSelect
    $grid.AutoSizeColumnsMode   = [System.Windows.Forms.DataGridViewAutoSizeColumnsMode]::Fill
    $grid.RowTemplate.Height    = 30
    $columns = @(
        @{ Name = 'Supplier';          Header = 'Leverancier' }
        @{ Name = 'Location';          Header = 'Locatie' }
        @{ Name = 'Product';           Header = 'Product' }
        @{ Name = 'CurrentStock';      Header = 'Voorraad' }
        @{ Name = 'AvgPerDay';         Header = 'Gem. per dag' }
        @{ Name = 'PackSize';          Header = 'Verpakking' }
        @{ Name = 'Packs';             Header = 'Pakken' }
        @{ Name = 'OrderQuantity';     Header = 'Te bestellen' }
        @{ Name = 'Reason';            Header = 'Reden' }
        @{ Name = 'PlannedActivities'; Header = 'Activiteiten' }
    )
    foreach ($definition in $columns) {
        $column = New-Object -TypeName System.Windows.Forms.DataGridViewTextBoxColumn
        $column.Name       = $definition.Name
        $column.HeaderText = $definition.Header
        $null = $grid.Columns.Add($column)
    }
    $grid.Columns['PlannedActivities'].Visible = $false
    $grid.Tag = $state
    $state.Grid = $grid

    $warning = New-Object -TypeName System.Windows.Forms.Label
    $warning.Name      = 'OrderWarnings'
    $warning.Dock      = [System.Windows.Forms.DockStyle]::Bottom
    $warning.AutoSize  = $false
    $warning.Height    = 60
    $warning.ForeColor = [System.Drawing.Color]::DarkOrange
    $warning.Text      = ''
    $state.WarningLabel = $warning
    $page.Tag = $state

    $Form.Add_Shown({
            param ($window)
            $found = $window.Controls.Find('OrderGrid', $true)
            if ($found.Count -gt 0) { Import-PSBarOrderGrid -State $found[0].Tag }
        })

    $page.Controls.Add($grid)
    $page.Controls.Add($warning)
    $page.Controls.Add($bar)
    $grid.BringToFront()
    $page
}
