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

    $font = New-Object -TypeName System.Drawing.Font -ArgumentList (Get-PSBarUiTheme).FontName, 12
    $page = New-PSBarUiTabPage -Name 'Order' -Title 'Bestellen' -Subtitle "Alle locaties $([char]0x203A) voorstel voor de komende bestelperiode"

    # The key figures; Show-PSBarOrderGrid fills them.
    $summary = New-PSBarUiSummaryBar -Item @(
        @{ Name = 'Lines';        Label = 'Regels';               Dot = 'DotBlue' }
        @{ Name = 'Suppliers';    Label = 'Leveranciers';         Dot = 'DotGrey' }
        @{ Name = 'Quantity';     Label = 'Te bestellen (stuks)'; Dot = 'DotGreen' }
        @{ Name = 'WithActivity'; Label = 'Met activiteit';       Dot = 'DotAmber' }
    )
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
        $label.ForeColor = Get-PSBarUiColor -Name MutedText
        $box = New-Object -TypeName System.Windows.Forms.ComboBox
        $box.Name          = $spec.Name
        $box.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
        $box.Width         = 220
        $box.FlatStyle     = [System.Windows.Forms.FlatStyle]::Flat
        $box.Margin        = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 3, 4, 12, 3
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
        $button.Margin      = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 0, 0, 10, 0
        # Mailen is the main action of this tab: blue. The others white.
        if ($spec.Key -eq 'MailButton') { Set-PSBarUiButtonStyle -Button $button -Kind Primary }
        else { Set-PSBarUiButtonStyle -Button $button }
        $bar.Controls.Add($button)
        $state[$spec.Key] = $button
    }
    $state.RefreshButton.Add_Click({ param ($source) Import-PSBarOrderGrid -State $source.Tag })
    $state.ExportButton.Add_Click({ param ($source) Export-PSBarUiOrder -State $source.Tag })
    $state.MailButton.Add_Click({ param ($source) Send-PSBarUiOrder -State $source.Tag })

    # --- The table and the warnings -------------------------------------------------------------
    $grid = New-Object -TypeName System.Windows.Forms.DataGridView
    $grid.Name          = 'OrderGrid'
    $grid.Dock          = [System.Windows.Forms.DockStyle]::Fill
    $grid.ReadOnly      = $true
    $grid.MultiSelect   = $false
    $grid.SelectionMode = [System.Windows.Forms.DataGridViewSelectionMode]::FullRowSelect
    Set-PSBarUiGridStyle -Grid $grid -FontSize 12 -RowHeight 32
    Add-PSBarUiGridColumn -Grid $grid -Name 'Supplier'          -Header 'Leverancier'  -Weight 16 -MinimumWidth 130
    Add-PSBarUiGridColumn -Grid $grid -Name 'Location'          -Header 'Locatie'      -Weight 12 -MinimumWidth 100
    Add-PSBarUiGridColumn -Grid $grid -Name 'Product'           -Header 'Product'      -Weight 24 -MinimumWidth 170
    Add-PSBarUiGridColumn -Grid $grid -Name 'CurrentStock'      -Header 'Voorraad'     -Weight 8  -MinimumWidth 80 -Numeric
    Add-PSBarUiGridColumn -Grid $grid -Name 'AvgPerDay'         -Header 'Gem. per dag' -Weight 8  -MinimumWidth 80 -Numeric
    Add-PSBarUiGridColumn -Grid $grid -Name 'PackSize'          -Header 'Verpakking'   -Weight 8  -MinimumWidth 90 -Numeric
    Add-PSBarUiGridColumn -Grid $grid -Name 'Packs'             -Header 'Pakken'       -Weight 7  -MinimumWidth 70 -Numeric
    Add-PSBarUiGridColumn -Grid $grid -Name 'OrderQuantity'     -Header 'Te bestellen' -Weight 9  -MinimumWidth 90 -Numeric
    Add-PSBarUiGridColumn -Grid $grid -Name 'Reason'            -Header 'Reden'        -Weight 11 -MinimumWidth 110
    Add-PSBarUiGridColumn -Grid $grid -Name 'PlannedActivities' -Header 'Activiteiten' -Weight 12 -MinimumWidth 110
    $grid.Columns['PlannedActivities'].Visible = $false
    $grid.Tag = $state
    $state.Grid = $grid

    $warning = New-Object -TypeName System.Windows.Forms.Label
    $warning.Name      = 'OrderWarnings'
    $warning.Dock      = [System.Windows.Forms.DockStyle]::Bottom
    $warning.AutoSize  = $false
    $warning.Height    = 60
    $warning.ForeColor = Get-PSBarUiColor -Name WarningText
    $warning.Text      = ''
    $state.WarningLabel = $warning
    $page.Tag = $state

    $state.Summary = $summary
    # While the proposal loads: a grey skeleton in the place of the table.
    $skeleton = New-PSBarUiSkeleton -Name 'OrderSkeleton' -Kind Table
    $state.Loading = @{ Data = $grid; Skeleton = $skeleton; Summary = $summary; Buttons = $bar }
    # Read the proposal the first time the tab is visible (Invoke-PSBarUiTabFirstShow):
    # it is slow, and not every user opens this tab.
    $state.OnFirstShow = {
        param ($tabState)
        Import-PSBarOrderGrid -State $tabState
    }
    # The search field of the top bar filters the products (Invoke-PSBarUiSearch);
    # Exporteren and Mailen take only the visible lines, as with the filters.
    $state.Search = ''
    $state.OnSearch = {
        param ($tabState)
        Show-PSBarOrderGrid -State $tabState
    }

    # The control added last docks first: the figures at the top, the
    # filters and buttons below them, the warnings at the bottom, and the
    # grid (or its skeleton) fills the rest. Both Fill controls must come
    # last in the docking order (index 0 and 1).
    $page.Controls.Add($grid)
    $page.Controls.Add($skeleton)
    $page.Controls.Add($warning)
    $page.Controls.Add($bar)
    $page.Controls.Add($summary)
    $page.Controls.SetChildIndex($skeleton, 0)
    $page.Controls.SetChildIndex($grid, 0)
    $page
}
