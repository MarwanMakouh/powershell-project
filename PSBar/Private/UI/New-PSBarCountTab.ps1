function New-PSBarCountTab {
    <#
    .SYNOPSIS
        Builds the tab 'Tellen' of the dashboard: a stock count and a delivery.

    .DESCRIPTION
        For a bar employee behind the counter, on a bar location: large
        letters and roomy rows.

          - a grid with every active product, sorted by category and name,
            with the columns Product, Categorie, Vorige telling and Nieuwe
            telling. Only Nieuwe telling can be edited
          - every cell is checked while the user types
            (ConvertFrom-PSBarCountGrid through Set-PSBarCountCellState): a
            wrong cell turns red with the reason as tooltip, and Opslaan is
            disabled as long as one cell is wrong
          - Opslaan saves the filled-in rows as one count with
            New-PSBarStockCount (Save-PSBarCountGrid); empty cells are
            skipped
          - Levering registreren opens a small window for one delivery
            (Add-PSBarUiDelivery)
          - Vernieuwen reads the products and the previous count again

        The products are read when the window is shown (Shown event), so an
        error appears in front of the window. Reading and saving go to the
        local database and take a moment: they run on the UI thread, with
        the wait cursor.

        The event handlers find the grid and the window through the control
        that raised the event (its Tag), not through variables of this
        function: those are gone when a handler runs.

    .PARAMETER Form
        The dashboard window.

    .EXAMPLE
        $page = New-PSBarCountTab -Form $form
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

    $bigFont  = New-Object -TypeName System.Drawing.Font -ArgumentList 'Segoe UI', 14
    $boldFont = New-Object -TypeName System.Drawing.Font -ArgumentList 'Segoe UI', 14, ([System.Drawing.FontStyle]::Bold)
    $page = New-PSBarUiTabPage -Name 'Count' -Title 'Tellen'

    # --- The grid -------------------------------------------------------------------------------
    $grid = New-Object -TypeName System.Windows.Forms.DataGridView
    $grid.Name                        = 'CountGrid'
    $grid.Dock                        = [System.Windows.Forms.DockStyle]::Fill
    $grid.Font                        = $bigFont
    $grid.AllowUserToAddRows          = $false
    $grid.AllowUserToDeleteRows       = $false
    $grid.AllowUserToResizeRows       = $false
    $grid.RowHeadersVisible           = $false
    $grid.MultiSelect                 = $false
    $grid.SelectionMode               = [System.Windows.Forms.DataGridViewSelectionMode]::CellSelect
    $grid.EditMode                    = [System.Windows.Forms.DataGridViewEditMode]::EditOnEnter
    $grid.AutoSizeColumnsMode         = [System.Windows.Forms.DataGridViewAutoSizeColumnsMode]::Fill
    $grid.ColumnHeadersHeightSizeMode = [System.Windows.Forms.DataGridViewColumnHeadersHeightSizeMode]::DisableResizing
    $grid.ColumnHeadersHeight         = 44
    $grid.RowTemplate.Height          = 40
    $grid.ColumnHeadersDefaultCellStyle.Font = $boldFont
    $grid.ShowCellToolTips            = $true

    $columns = @(
        @{ Name = 'Product';   Header = 'Product';        Weight = 40; ReadOnly = $true }
        @{ Name = 'Category';  Header = 'Categorie';      Weight = 25; ReadOnly = $true }
        @{ Name = 'Previous';  Header = 'Vorige telling'; Weight = 15; ReadOnly = $true }
        @{ Name = 'NewCount';  Header = 'Nieuwe telling'; Weight = 20; ReadOnly = $false }
    )
    foreach ($definition in $columns) {
        $column = New-Object -TypeName System.Windows.Forms.DataGridViewTextBoxColumn
        $column.Name       = $definition.Name
        $column.HeaderText = $definition.Header
        $column.FillWeight = $definition.Weight
        $column.ReadOnly   = $definition.ReadOnly
        $column.SortMode   = [System.Windows.Forms.DataGridViewColumnSortMode]::NotSortable
        $null = $grid.Columns.Add($column)
    }
    $grid.Columns['Previous'].DefaultCellStyle.Alignment = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleRight
    $grid.Columns['NewCount'].DefaultCellStyle.Alignment = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleRight
    $grid.Columns['NewCount'].DefaultCellStyle.BackColor = [System.Drawing.Color]::LightYellow
    $grid.Columns['NewCount'].DefaultCellStyle.Font      = $boldFont
    $grid.Columns['NewCount'].MaxInputLength             = 10

    # --- The buttons ------------------------------------------------------------------------------
    $buttons = New-Object -TypeName System.Windows.Forms.FlowLayoutPanel
    $buttons.Name         = 'CountButtons'
    $buttons.Dock         = [System.Windows.Forms.DockStyle]::Top
    $buttons.AutoSize     = $true
    $buttons.Padding      = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 0, 0, 0, 8
    $buttons.WrapContents = $true

    $buttonSpecs = @(
        @{ Name = 'SaveButton';     Text = 'Opslaan' }
        @{ Name = 'DeliveryButton'; Text = 'Levering registreren' }
        @{ Name = 'RefreshButton';  Text = 'Vernieuwen' }
    )
    $made = @{}
    foreach ($spec in $buttonSpecs) {
        $button = New-Object -TypeName System.Windows.Forms.Button
        $button.Name     = $spec.Name
        $button.Text     = $spec.Text
        $button.Font     = $bigFont
        $button.AutoSize = $true
        $button.MinimumSize = New-Object -TypeName System.Drawing.Size -ArgumentList 200, 52
        $button.Tag      = @{ Grid = $grid; Form = $Form }
        $buttons.Controls.Add($button)
        $made[$spec.Name] = $button
    }
    $hint = New-Object -TypeName System.Windows.Forms.Label
    $hint.Name     = 'CountHint'
    $hint.AutoSize = $true
    $hint.Font     = New-Object -TypeName System.Drawing.Font -ArgumentList 'Segoe UI', 11
    $hint.Padding  = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 12, 16, 0, 0
    $hint.Text     = 'Typ het getelde aantal in de gele kolom. Lege cellen worden overgeslagen.'
    $buttons.Controls.Add($hint)

    $grid.Tag = @{ Form = $Form; SaveButton = $made['SaveButton'] }

    # --- Events ---------------------------------------------------------------------------------
    # While typing: check the text of the cell that is being edited. The
    # editing control is reused for every cell, so the handler is added once.
    $grid.Add_EditingControlShowing({
            param ($editedGrid, $info)
            $editor = $info.Control
            if ($editor.Tag -ne 'PSBarCountEditor') {
                $editor.Tag = 'PSBarCountEditor'
                $editor.Add_TextChanged({
                        param ($textBox)
                        $owner = $textBox.EditingControlDataGridView
                        if (($null -eq $owner) -or ($null -eq $owner.CurrentCell)) { return }
                        $isValid = Set-PSBarCountCellState -Grid $owner -Cell $owner.CurrentCell -Text $textBox.Text
                        if ($isValid) { $textBox.BackColor = [System.Drawing.SystemColors]::Window }
                        else { $textBox.BackColor = [System.Drawing.Color]::LightCoral }
                    })
            }
            Write-Verbose "Editing a cell of $($editedGrid.Name)."
        })
    # After editing, or after a paste: check the value that was kept.
    $grid.Add_CellEndEdit({
            param ($source, $info)
            $cell = $source.Rows[$info.RowIndex].Cells[$info.ColumnIndex]
            $null = Set-PSBarCountCellState -Grid $source -Cell $cell -Text ([string]$cell.Value)
        })

    $made['SaveButton'].Add_Click({
            param ($source)
            Save-PSBarCountGrid -Grid $source.Tag.Grid -Form $source.Tag.Form
        })
    $made['DeliveryButton'].Add_Click({
            param ($source)
            Add-PSBarUiDelivery -Grid $source.Tag.Grid -Form $source.Tag.Form
        })
    $made['RefreshButton'].Add_Click({
            param ($source)
            Import-PSBarCountGrid -Grid $source.Tag.Grid -Form $source.Tag.Form
        })
    # Read the products once the window is on the screen.
    $Form.Add_Shown({
            param ($window)
            $found = $window.Controls.Find('CountGrid', $true)
            if ($found.Count -gt 0) { Import-PSBarCountGrid -Grid $found[0] -Form $window }
        })

    # The grid fills what the buttons (docked at the top) leave free.
    $page.Controls.Add($grid)
    $page.Controls.Add($buttons)
    $grid.BringToFront()
    $page
}
