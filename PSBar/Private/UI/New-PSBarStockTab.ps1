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

    if ($isCentral) {
        $label = New-Object -TypeName System.Windows.Forms.Label
        $label.Text     = 'Locatie'
        $label.AutoSize = $true
        $label.Padding  = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 0, 8, 0, 0
        $label.ForeColor = Get-PSBarUiColor -Name MutedText
        $location = New-Object -TypeName System.Windows.Forms.ComboBox
        $location.Name          = 'StockLocation'
        $location.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
        $location.Width         = 240
        $location.FlatStyle     = [System.Windows.Forms.FlatStyle]::Flat
        $location.Margin        = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 3, 4, 3, 3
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
    Set-PSBarUiButtonStyle -Button $refresh
    $refresh.Add_Click({
            param ($source)
            Import-PSBarStockGrid -State $source.Tag
        })
    $bar.Controls.Add($belowOnly)
    $bar.Controls.Add($refresh)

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

    $Form.Add_Shown({
            param ($window)
            $found = $window.Controls.Find('StockGrid', $true)
            if ($found.Count -gt 0) { Import-PSBarStockGrid -State $found[0].Tag }
        })

    $state.Summary = $summary
    # The control added last docks first: the figures at the top, the
    # filters below them, and the grid fills the rest.
    $page.Controls.Add($grid)
    $page.Controls.Add($bar)
    $page.Controls.Add($summary)
    $grid.BringToFront()
    $page
}
