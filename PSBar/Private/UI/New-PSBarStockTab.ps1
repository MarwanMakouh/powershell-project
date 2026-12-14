function New-PSBarStockTab {
    <#
    .SYNOPSIS
        Builds the tab 'Voorraad' of the dashboard: the current stock per product.

    .DESCRIPTION
        Shows the output of Get-PSBarStock in a table:

          - on a bar location: the stock of that location
          - on the central host: a drop-down list Locatie (Alle, or one
            location), and a column Locatie
          - a product below its minimum has a red background, a product
            that was never counted a grey one (Get-PSBarStockRowStyle)
          - the check box Enkel onder minimum shows only the red lines
          - the button Vernieuwen reads the stock again

        The stock is read once (Import-PSBarStockGrid) and the list and the
        check box only filter what is there (Show-PSBarStockGrid). Get-PSBarStock
        reads the local or the central database, which is quick, so it runs
        on the UI thread with the wait cursor.

        The controls share one hashtable (the state of the tab) through
        their Tag, so every event handler finds the others.

    .PARAMETER Form
        The dashboard window.

    .EXAMPLE
        $page = New-PSBarStockTab -Form $form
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

    $isCentral = ($Form.Tag -is [hashtable]) -and ($Form.Tag['HostRole'] -eq 'Central')
    $font = New-Object -TypeName System.Drawing.Font -ArgumentList 'Segoe UI', 12
    $page = New-PSBarUiTabPage -Name 'Stock' -Title 'Voorraad'
    $state = @{ Form = $Form; IsCentral = $isCentral; Lines = @(); Filling = $false }

    # --- Filters and button ---------------------------------------------------------------------
    $bar = New-Object -TypeName System.Windows.Forms.FlowLayoutPanel
    $bar.Name     = 'StockBar'
    $bar.Dock     = [System.Windows.Forms.DockStyle]::Top
    $bar.AutoSize = $true
    $bar.Font     = $font
    $bar.Padding  = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 0, 0, 0, 8

    if ($isCentral) {
        $label = New-Object -TypeName System.Windows.Forms.Label
        $label.Text     = 'Locatie'
        $label.AutoSize = $true
        $label.Padding  = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 0, 8, 0, 0
        $location = New-Object -TypeName System.Windows.Forms.ComboBox
        $location.Name          = 'StockLocation'
        $location.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
        $location.Width         = 240
        $location.Tag           = $state
        $null = $location.Items.Add('Alle')
        $location.SelectedIndex = 0
        $location.Add_SelectedIndexChanged({
                param ($source)
                if (-not $source.Tag.Filling) { Show-PSBarStockGrid -State $source.Tag }
            })
        $bar.Controls.Add($label)
        $bar.Controls.Add($location)
        $state.LocationBox = $location
    }

    $belowOnly = New-Object -TypeName System.Windows.Forms.CheckBox
    $belowOnly.Name     = 'StockBelowOnly'
    $belowOnly.Text     = 'Enkel onder minimum'
    $belowOnly.AutoSize = $true
    $belowOnly.Padding  = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 12, 6, 0, 0
    $belowOnly.Tag      = $state
    $belowOnly.Add_CheckedChanged({
            param ($source)
            Show-PSBarStockGrid -State $source.Tag
        })
    $state.BelowOnly = $belowOnly

    $refresh = New-Object -TypeName System.Windows.Forms.Button
    $refresh.Name        = 'StockRefresh'
    $refresh.Text        = 'Vernieuwen'
    $refresh.AutoSize    = $true
    $refresh.MinimumSize = New-Object -TypeName System.Drawing.Size -ArgumentList 140, 40
    $refresh.Tag         = $state
    $refresh.Add_Click({
            param ($source)
            Import-PSBarStockGrid -State $source.Tag
        })
    $bar.Controls.Add($belowOnly)
    $bar.Controls.Add($refresh)

    # --- The table -----------------------------------------------------------------------------
    $grid = New-Object -TypeName System.Windows.Forms.DataGridView
    $grid.Name                  = 'StockGrid'
    $grid.Dock                  = [System.Windows.Forms.DockStyle]::Fill
    $grid.Font                  = $font
    $grid.ReadOnly              = $true
    $grid.AllowUserToAddRows    = $false
    $grid.AllowUserToDeleteRows = $false
    $grid.RowHeadersVisible     = $false
    $grid.SelectionMode         = [System.Windows.Forms.DataGridViewSelectionMode]::FullRowSelect
    $grid.AutoSizeColumnsMode   = [System.Windows.Forms.DataGridViewAutoSizeColumnsMode]::Fill
    $grid.RowTemplate.Height    = 32
    $columns = @(
        @{ Name = 'Location';     Header = 'Locatie' }
        @{ Name = 'Product';      Header = 'Product' }
        @{ Name = 'Category';     Header = 'Categorie' }
        @{ Name = 'LastCount';    Header = 'Laatste telling' }
        @{ Name = 'Counted';      Header = 'Geteld' }
        @{ Name = 'Delivered';    Header = 'Geleverd sinds' }
        @{ Name = 'CurrentStock'; Header = 'Voorraad' }
        @{ Name = 'MinStock';     Header = 'Minimum' }
    )
    foreach ($definition in $columns) {
        $column = New-Object -TypeName System.Windows.Forms.DataGridViewTextBoxColumn
        $column.Name       = $definition.Name
        $column.HeaderText = $definition.Header
        $null = $grid.Columns.Add($column)
    }
    $grid.Columns['Location'].Visible = $isCentral
    $state.Grid = $grid
    $grid.Tag   = $state
    $page.Tag   = $state

    $Form.Add_Shown({
            param ($window)
            $found = $window.Controls.Find('StockGrid', $true)
            if ($found.Count -gt 0) { Import-PSBarStockGrid -State $found[0].Tag }
        })

    $page.Controls.Add($grid)
    $page.Controls.Add($bar)
    $grid.BringToFront()
    $page
}
