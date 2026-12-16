function New-PSBarStockTab {
    <#
    .SYNOPSIS
        Builds the tab 'Voorraad' of the dashboard: the current stock per product.

    .DESCRIPTION
        Shows the output of Get-PSBarStock in a table:

          - on a bar location: the stock of that location
          - on the central host: filter buttons Alle, then one per
            location (version 1.5.0, New-PSBarUiSegment), and a column
            Locatie
          - a product below its minimum has a red background, a product
            that was never counted a grey one (Get-PSBarStockRowStyle)
          - the filter buttons Alles and Onder minimum: Onder minimum shows
            only the red lines
          - the button Vernieuwen reads the stock again
          - on the central host, for a Manager (or an Admin): the button
            + Nieuw product, which opens a side panel on the right to add a
            product to the catalog (version 1.5.0, New-PSBarProductPanel)

        The stock is read once (Import-PSBarStockGrid) and the filter
        buttons only filter what is there (Show-PSBarStockGrid). Get-PSBarStock
        reads the local or the central database; it runs in the background,
        the first time the tab is visible, with a skeleton in the place of
        the table until the stock is there.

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
    $font = New-Object -TypeName System.Drawing.Font -ArgumentList (Get-PSBarUiTheme).FontName, 12
    $subtitle = "$env:COMPUTERNAME $([char]0x203A) laatste telling plus de leveringen sinds die telling"
    if ($isCentral) { $subtitle = "Alle locaties $([char]0x203A) na de laatste synchronisatie" }
    $page = New-PSBarUiTabPage -Name 'Stock' -Title 'Voorraad' -Subtitle $subtitle

    # The key figures; Show-PSBarStockGrid fills them. The fourth one is the
    # number of locations centrally, the latest count on a bar location.
    $fourth = @{ Name = 'LastCount'; Label = 'Laatste telling'; Dot = 'DotGrey' }
    if ($isCentral) { $fourth = @{ Name = 'Locations'; Label = 'Locaties'; Dot = 'DotAmber' } }
    $summary = New-PSBarUiSummaryBar -Item @(
        @{ Name = 'Products'; Label = 'Producten';     Dot = 'DotBlue' }
        @{ Name = 'Below';    Label = 'Onder minimum'; Dot = 'DotRed' }
        @{ Name = 'NoCount';  Label = 'Nooit geteld';  Dot = 'DotGrey' }
        $fourth
    )
    $state = @{ Form = $Form; IsCentral = $isCentral; Lines = @(); Filling = $false }

    # --- Filters and button ---------------------------------------------------------------------
    $bar = New-Object -TypeName System.Windows.Forms.FlowLayoutPanel
    $bar.Name     = 'StockBar'
    $bar.Dock     = [System.Windows.Forms.DockStyle]::Top
    $bar.AutoSize = $true
    $bar.Font     = $font
    $bar.Padding  = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 0, 0, 0, 8

    # Filter buttons instead of a drop-down list and a check box: one click
    # filters, and you see at once what is filtered.
    $showAgain = {
        param ($tabState)
        Show-PSBarStockGrid -State $tabState
    }
    $belowOnly = New-PSBarUiSegment -Name 'StockBelowOnly' -Option 'Alles', 'Onder minimum' -OnChange $showAgain -Context $state
    $state.BelowFilter = $belowOnly
    if ($isCentral) {
        # The locations come after reading the stock (Import-PSBarStockGrid).
        $location = New-PSBarUiSegment -Name 'StockLocation' -Option 'Alle' -OnChange $showAgain -Context $state
        $state.LocationFilter = $location
    }

    $refresh = New-Object -TypeName System.Windows.Forms.Button
    $refresh.Name        = 'StockRefresh'
    $refresh.Text        = 'Vernieuwen'
    $refresh.AutoSize    = $true
    $refresh.MinimumSize = New-Object -TypeName System.Drawing.Size -ArgumentList 140, 40
    $refresh.Tag         = $state
    Set-PSBarUiButtonStyle -Button $refresh
    $refresh.Add_Click({
            param ($source)
            Import-PSBarStockGrid -State $source.Tag
        })
    $bar.Controls.Add($refresh)
    $bar.Controls.Add($belowOnly)
    if ($isCentral) { $bar.Controls.Add($state.LocationFilter) }

    # + Nieuw product: only centrally, where the catalog is, and only for a
    # role that may add products (New-PSBarProduct asks Manager).
    $roles = @()
    if ($Form.Tag -is [hashtable]) { $roles = @($Form.Tag['Role']) }
    $mayAdd = $isCentral -and (($roles -contains 'Manager') -or ($roles -contains 'Admin'))
    if ($mayAdd) {
        $newProduct = New-Object -TypeName System.Windows.Forms.Button
        $newProduct.Name        = 'StockNewProduct'
        $newProduct.Text        = '+ Nieuw product'
        $newProduct.AutoSize    = $true
        $newProduct.MinimumSize = New-Object -TypeName System.Drawing.Size -ArgumentList 160, 40
        $newProduct.Margin      = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 0, 0, 10, 0
        $newProduct.Tag         = $state
        $newProduct.Add_Click({ param ($source) Show-PSBarProductPanel -State $source.Tag })
        Set-PSBarUiButtonStyle -Button $newProduct -Kind Primary
        $bar.Controls.Add($newProduct)
        $bar.Controls.SetChildIndex($newProduct, 0)
        $state.NewProductButton = $newProduct
    }

    # --- The table -----------------------------------------------------------------------------
    $grid = New-Object -TypeName System.Windows.Forms.DataGridView
    $grid.Name          = 'StockGrid'
    $grid.Dock          = [System.Windows.Forms.DockStyle]::Fill
    $grid.ReadOnly      = $true
    $grid.MultiSelect   = $false
    $grid.SelectionMode = [System.Windows.Forms.DataGridViewSelectionMode]::FullRowSelect
    Set-PSBarUiGridStyle -Grid $grid -FontSize 12 -RowHeight 34
    Add-PSBarUiGridColumn -Grid $grid -Name 'Location'     -Header 'Locatie'         -Weight 13 -MinimumWidth 100
    Add-PSBarUiGridColumn -Grid $grid -Name 'Product'      -Header 'Product'         -Weight 30 -MinimumWidth 180
    Add-PSBarUiGridColumn -Grid $grid -Name 'Category'     -Header 'Categorie'       -Weight 12 -MinimumWidth 90
    Add-PSBarUiGridColumn -Grid $grid -Name 'LastCount'    -Header 'Laatste telling' -Weight 15 -MinimumWidth 140
    Add-PSBarUiGridColumn -Grid $grid -Name 'Counted'      -Header 'Geteld'          -Weight 8  -MinimumWidth 70 -Numeric
    Add-PSBarUiGridColumn -Grid $grid -Name 'Delivered'    -Header 'Geleverd sinds'  -Weight 9  -MinimumWidth 80 -Numeric
    Add-PSBarUiGridColumn -Grid $grid -Name 'CurrentStock' -Header 'Voorraad'        -Weight 9  -MinimumWidth 80 -Numeric
    Add-PSBarUiGridColumn -Grid $grid -Name 'MinStock'     -Header 'Minimum'         -Weight 9  -MinimumWidth 80 -Numeric
    $grid.Columns['Location'].Visible = $isCentral
    $state.Grid = $grid
    $grid.Tag   = $state
    $page.Tag   = $state

    $state.Summary = $summary
    # While the stock loads: a grey skeleton in the place of the table.
    $skeleton = New-PSBarUiSkeleton -Name 'StockSkeleton' -Kind Table
    $state.Loading = @{ Data = $grid; Skeleton = $skeleton; Summary = $summary; Buttons = $bar }
    # Read the stock the first time the tab is visible (Invoke-PSBarUiTabFirstShow).
    $state.OnFirstShow = {
        param ($tabState)
        Import-PSBarStockGrid -State $tabState
    }
    # The search field of the top bar filters the products (Invoke-PSBarUiSearch).
    $state.Search = ''
    $state.OnSearch = {
        param ($tabState)
        Show-PSBarStockGrid -State $tabState
    }

    # The control added last docks first: the figures at the top, the
    # filters below them, and the grid (or its skeleton) fills the rest.
    # Both Fill controls must come last in the docking order (index 0 and 1).
    $page.Controls.Add($grid)
    $page.Controls.Add($skeleton)
    $page.Controls.Add($bar)
    $page.Controls.Add($summary)
    $page.Controls.SetChildIndex($skeleton, 0)
    $page.Controls.SetChildIndex($grid, 0)
    # The side panel Nieuw product: added last, so it docks first and takes
    # the right side over the full height of the tab.
    if ($mayAdd) {
        $state.ProductPanel = New-PSBarProductPanel -State $state
        $page.Controls.Add($state.ProductPanel)
    }
    $page
}
