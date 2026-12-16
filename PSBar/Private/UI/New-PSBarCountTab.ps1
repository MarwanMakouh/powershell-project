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

        The products are read the first time the tab is visible
        (Invoke-PSBarUiTabFirstShow), in the background, with a skeleton in
        the place of the grid until they are there (Import-PSBarCountGrid).
        Saving goes to the local database and takes a moment: it runs on
        the UI thread, with the wait cursor.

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

    $fontName = (Get-PSBarUiTheme).FontName
    $bigFont  = New-Object -TypeName System.Drawing.Font -ArgumentList $fontName, 14
    $boldFont = New-Object -TypeName System.Drawing.Font -ArgumentList $fontName, 14, ([System.Drawing.FontStyle]::Bold)
    $page = New-PSBarUiTabPage -Name 'Count' -Title 'Tellen' -Subtitle "$env:COMPUTERNAME $([char]0x203A) de telling van vandaag"

    # The key figures above the buttons; Update-PSBarCountSummary fills them.
    $summary = New-PSBarUiSummaryBar -Item @(
        @{ Name = 'Products';  Label = 'Producten';       Dot = 'DotBlue' }
        @{ Name = 'Filled';    Label = 'Ingevuld';        Dot = 'DotGreen' }
        @{ Name = 'Invalid';   Label = 'Fout';            Dot = 'DotRed' }
        @{ Name = 'LastCount'; Label = 'Laatste telling'; Dot = 'DotGrey' }
    )

    # --- The grid -------------------------------------------------------------------------------
    $grid = New-Object -TypeName System.Windows.Forms.DataGridView
    $grid.Name             = 'CountGrid'
    $grid.Dock             = [System.Windows.Forms.DockStyle]::Fill
    $grid.MultiSelect      = $false
    $grid.SelectionMode    = [System.Windows.Forms.DataGridViewSelectionMode]::CellSelect
    $grid.EditMode         = [System.Windows.Forms.DataGridViewEditMode]::EditOnEnter
    $grid.ShowCellToolTips = $true
    # Large letters and roomy rows: this is used behind a counter.
    Set-PSBarUiGridStyle -Grid $grid -FontSize 14 -RowHeight 42

    Add-PSBarUiGridColumn -Grid $grid -Name 'Product'  -Header 'Product'        -Weight 42 -MinimumWidth 200 -ReadOnly
    Add-PSBarUiGridColumn -Grid $grid -Name 'Category' -Header 'Categorie'      -Weight 20 -MinimumWidth 110 -ReadOnly
    Add-PSBarUiGridColumn -Grid $grid -Name 'Previous' -Header 'Vorige telling' -Weight 18 -MinimumWidth 110 -ReadOnly -Numeric
    Add-PSBarUiGridColumn -Grid $grid -Name 'NewCount' -Header 'Nieuwe telling' -Weight 20 -MinimumWidth 130 -Numeric

    # Only Nieuwe telling is for input: yellow, bold, and a stronger yellow
    # when it is the cell being typed in. The other cells do not look selected at
    # all, so the eye goes to the yellow column.
    # No alternating row colour here: it would win over the yellow of the
    # column (a row style comes before a column style).
    $grid.DefaultCellStyle.SelectionBackColor = Get-PSBarUiColor -Name Surface
    $grid.AlternatingRowsDefaultCellStyle.BackColor = [System.Drawing.Color]::Empty
    $inputStyle = $grid.Columns['NewCount'].DefaultCellStyle
    $inputStyle.BackColor          = Get-PSBarUiColor -Name Input
    $inputStyle.SelectionBackColor = Get-PSBarUiColor -Name InputActive
    $inputStyle.SelectionForeColor = Get-PSBarUiColor -Name Text
    $inputStyle.Font               = $boldFont
    $grid.Columns['NewCount'].MaxInputLength = 10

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
        $button.Margin   = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 0, 0, 10, 0
        # Opslaan is the main action of this tab: blue. The others white.
        if ($spec.Name -eq 'SaveButton') { Set-PSBarUiButtonStyle -Button $button -Kind Primary }
        else { Set-PSBarUiButtonStyle -Button $button }
        $buttons.Controls.Add($button)
        $made[$spec.Name] = $button
    }
    $hint = New-Object -TypeName System.Windows.Forms.Label
    $hint.Name     = 'CountHint'
    $hint.AutoSize = $true
    $hint.Font     = New-Object -TypeName System.Drawing.Font -ArgumentList $fontName, 11
    $hint.ForeColor = Get-PSBarUiColor -Name MutedText
    $hint.Padding  = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 12, 16, 0, 0
    $hint.Text     = 'Typ het getelde aantal in de gele kolom. Lege cellen worden overgeslagen.'
    $buttons.Controls.Add($hint)

    # A filter button per category; the categories come after loading
    # (Import-PSBarCountGrid).
    $categories = New-PSBarUiSegment -Name 'CountCategory' -Option 'Alle' -Context $grid -OnChange {
        param ($countGrid)
        Show-PSBarCountFilter -Grid $countGrid
    }
    # Right after the buttons; the hint moves to the next line.
    $buttons.Controls.Add($categories)
    $buttons.Controls.SetChildIndex($categories, $buttons.Controls.IndexOf($hint))
    $buttons.SetFlowBreak($categories, $true)

    $grid.Tag = @{ Form = $Form; SaveButton = $made['SaveButton']; Summary = $summary; Lines = @(); CategoryFilter = $categories }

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
                        if ($isValid) { $textBox.BackColor = Get-PSBarUiColor -Name Surface }
                        else { $textBox.BackColor = Get-PSBarUiColor -Name Danger }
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
    # While the products load: a grey skeleton in the place of the grid.
    $skeleton = New-PSBarUiSkeleton -Name 'CountSkeleton' -Kind Table
    $grid.Tag['Loading'] = @{ Data = $grid; Skeleton = $skeleton; Summary = $summary; Buttons = $buttons }

    # Read the products the first time the tab is visible (Invoke-PSBarUiTabFirstShow).
    $page.Tag = @{
        Grid        = $grid
        Form        = $Form
        OnFirstShow = {
            param ($tabTag)
            Import-PSBarCountGrid -Grid $tabTag.Grid -Form $tabTag.Form
        }
        # The search field of the top bar filters the products (Invoke-PSBarUiSearch).
        Search      = ''
        OnSearch    = {
            param ($tabTag)
            $tabTag.Grid.Tag['Search'] = $tabTag.Search
            Show-PSBarCountFilter -Grid $tabTag.Grid
        }
    }

    # The control added last docks first: the figures at the top, the
    # buttons below them, and the grid (or its skeleton) fills the rest.
    # Both Fill controls must come last in the docking order (index 0 and 1).
    $page.Controls.Add($grid)
    $page.Controls.Add($skeleton)
    $page.Controls.Add($buttons)
    $page.Controls.Add($summary)
    $page.Controls.SetChildIndex($skeleton, 0)
    $page.Controls.SetChildIndex($grid, 0)
    $page
}
