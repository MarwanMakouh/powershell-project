BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

    # A line of Get-PSBarStock (only what the tab reads).
    function New-StockLine {
        param ([string]$Location = 'Cafetaria', [string]$Product = 'Cola', $CurrentStock = 20, $BelowMinimum = $false)
        [PSCustomObject]@{
            PSTypeName = 'PSBar.Stock'; Location = $Location; Product = $Product; Category = 'Frisdrank'
            LastCountUtc = '2026-12-14T09:30:00Z'; LastCountQuantity = 18; DeliveredSince = 2
            CurrentStock = $CurrentStock; MinStock = 12; BelowMinimum = $BelowMinimum
        }
    }

    # A line of Get-PSBarOrderProposal (only what the tab reads).
    function New-OrderLine {
        param ([string]$Supplier = 'Drankcentrale', [string]$Location = 'Cafetaria', [string]$Product = 'Cola', [switch]$WithActivities)
        $line = [ordered]@{
            PSTypeName = 'PSBar.OrderLine'; Location = $Location; Supplier = $Supplier; Product = $Product
            CurrentStock = 4; AvgPerDay = 2.5; PackSize = 24; Packs = 1; OrderQuantity = 24; Reason = 'Consumption'
        }
        if ($WithActivities) { $line['PlannedActivities'] = 'Sportdag' }
        [PSCustomObject]$line
    }
}

Describe 'Get-PSBarStockRowStyle' {
    It 'is <Expected> for CurrentStock <Stock> and BelowMinimum <Below>' -ForEach @(
        @{ Stock = 20; Below = $false; Expected = 'Normal' }
        @{ Stock = 5; Below = $true; Expected = 'Below' }
        @{ Stock = 0; Below = $true; Expected = 'Below' }
        @{ Stock = $null; Below = $null; Expected = 'NoCount' }
        @{ Stock = ''; Below = $null; Expected = 'NoCount' }
        @{ Stock = 5; Below = 'True'; Expected = 'Below' }
    ) {
        $line = New-StockLine -CurrentStock $Stock -BelowMinimum $Below

        InModuleScope PSBar -Parameters @{ Line = $line } { Get-PSBarStockRowStyle -Line $Line } | Should -Be $Expected
    }

    It 'never calls an unknown stock below the minimum' {
        $line = New-StockLine -CurrentStock $null -BelowMinimum $true

        InModuleScope PSBar -Parameters @{ Line = $line } { Get-PSBarStockRowStyle -Line $Line } | Should -Be 'NoCount'
    }
}

Describe 'Select-PSBarOrderLine' {
    BeforeAll {
        $lines = @(
            (New-OrderLine -Supplier 'Drankcentrale' -Location 'Cafetaria' -Product 'Cola'),
            (New-OrderLine -Supplier 'Drankcentrale' -Location 'Afdelingsbar' -Product 'Water'),
            (New-OrderLine -Supplier 'Brouwerij Het Anker' -Location 'Cafetaria' -Product 'Bier')
        )
    }

    It 'keeps every line with Alle for both' {
        @(InModuleScope PSBar -Parameters @{ Lines = $lines } { Select-PSBarOrderLine -Line $Lines -Supplier 'Alle' -Location 'Alle' }).Count | Should -Be 3
    }

    It 'treats an empty value as Alle' {
        @(InModuleScope PSBar -Parameters @{ Lines = $lines } { Select-PSBarOrderLine -Line $Lines -Supplier '' -Location $null }).Count | Should -Be 3
    }

    It 'filters on the supplier, case-insensitive, and keeps the order' {
        $result = @(InModuleScope PSBar -Parameters @{ Lines = $lines } { Select-PSBarOrderLine -Line $Lines -Supplier 'drankcentrale' -Location 'Alle' })

        @($result | ForEach-Object { $_.Product }) | Should -Be @('Cola', 'Water')
    }

    It 'filters on the location' {
        $result = @(InModuleScope PSBar -Parameters @{ Lines = $lines } { Select-PSBarOrderLine -Line $Lines -Supplier 'Alle' -Location 'Cafetaria' })

        @($result | ForEach-Object { $_.Product }) | Should -Be @('Cola', 'Bier')
    }

    It 'filters on both' {
        $result = @(InModuleScope PSBar -Parameters @{ Lines = $lines } { Select-PSBarOrderLine -Line $Lines -Supplier 'Drankcentrale' -Location 'Afdelingsbar' })

        @($result | ForEach-Object { $_.Product }) | Should -Be @('Water')
    }

    It 'returns nothing for an unknown supplier, and nothing for no lines' {
        @(InModuleScope PSBar -Parameters @{ Lines = $lines } { Select-PSBarOrderLine -Line $Lines -Supplier 'Onbekend' }).Count | Should -Be 0
        @(InModuleScope PSBar { Select-PSBarOrderLine -Line @() -Supplier 'Alle' }).Count | Should -Be 0
    }
}

Describe 'ConvertTo-PSBarUiLocalTime' {
    It 'shows a UTC text in the local time of this computer' {
        $expected = ([datetime]::SpecifyKind([datetime]'2026-12-14T09:30:00', [DateTimeKind]::Utc)).ToLocalTime().ToString('dd-MM-yyyy HH:mm')

        InModuleScope PSBar { ConvertTo-PSBarUiLocalTime -Value '2026-12-14T09:30:00Z' } | Should -Be $expected
    }

    It 'gives an empty text for $null, an empty text and no time' {
        InModuleScope PSBar { ConvertTo-PSBarUiLocalTime -Value $null } | Should -Be ''
        InModuleScope PSBar { ConvertTo-PSBarUiLocalTime -Value '' } | Should -Be ''
        InModuleScope PSBar { ConvertTo-PSBarUiLocalTime -Value 'never' } | Should -Be ''
    }
}

Describe 'Export-PSBarUiOrder and Send-PSBarUiOrder' {
    BeforeEach {
        Mock -ModuleName PSBar -CommandName Show-PSBarUiMessage -MockWith { }
        Mock -ModuleName PSBar -CommandName Show-PSBarUiError -MockWith { }
        Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith { @{ ExportPath = 'C:\ProgramData\PSBar\export'; Mail = @{ To = 'bestellingen@bar.lab' } } }
        Mock -ModuleName PSBar -CommandName Select-PSBarUiFolder -MockWith { 'C:\Bestellingen' }
        Mock -ModuleName PSBar -CommandName Export-PSBarOrderProposal -MockWith { [PSCustomObject]@{ FullName = 'C:\Bestellingen\bestelvoorstel.xlsx' } }
        Mock -ModuleName PSBar -CommandName Invoke-Item -MockWith { }
        Mock -ModuleName PSBar -CommandName Send-PSBarOrderProposal -MockWith { }
        Mock -ModuleName PSBar -CommandName Show-PSBarUiQuestion -MockWith { $true }

        $state = @{
            Form        = [PSCustomObject]@{ UseWaitCursor = $false; Tag = @{} }
            SupplierBox = [PSCustomObject]@{ SelectedItem = 'Drankcentrale' }
            LocationBox = [PSCustomObject]@{ SelectedItem = 'Alle' }
            Lines       = @(
                (New-OrderLine -Supplier 'Drankcentrale' -Product 'Cola'),
                (New-OrderLine -Supplier 'Brouwerij Het Anker' -Product 'Bier')
            )
        }
    }

    It 'exports only the visible lines to the chosen folder as Excel, and opens the folder' {
        InModuleScope PSBar -Parameters @{ State = $state } { Export-PSBarUiOrder -State $State }

        Should -Invoke -ModuleName PSBar -CommandName Select-PSBarUiFolder -Times 1 -Exactly -ParameterFilter { $SelectedPath -eq 'C:\ProgramData\PSBar\export' }
        Should -Invoke -ModuleName PSBar -CommandName Export-PSBarOrderProposal -ParameterFilter { ($Path -eq 'C:\Bestellingen') -and ($Format -eq 'Excel') -and ($InputObject.Product -eq 'Cola') }
        Should -Invoke -ModuleName PSBar -CommandName Export-PSBarOrderProposal -Times 0 -Exactly -ParameterFilter { $InputObject.Product -eq 'Bier' }
        Should -Invoke -ModuleName PSBar -CommandName Invoke-Item -Times 1 -Exactly -ParameterFilter { $LiteralPath -eq 'C:\Bestellingen' }
    }

    It 'exports nothing when the user cancels the folder dialog' {
        Mock -ModuleName PSBar -CommandName Select-PSBarUiFolder -MockWith { }

        InModuleScope PSBar -Parameters @{ State = $state } { Export-PSBarUiOrder -State $State }

        Should -Invoke -ModuleName PSBar -CommandName Export-PSBarOrderProposal -Times 0 -Exactly
    }

    It 'shows the error when the export fails, for example without ImportExcel' {
        Mock -ModuleName PSBar -CommandName Export-PSBarOrderProposal -MockWith { throw 'The module ImportExcel is not installed.' }

        InModuleScope PSBar -Parameters @{ State = $state } { Export-PSBarUiOrder -State $State }

        Should -Invoke -ModuleName PSBar -CommandName Show-PSBarUiError -Times 1 -Exactly -ParameterFilter { $Action -eq 'Het bestelvoorstel exporteren' }
        Should -Invoke -ModuleName PSBar -CommandName Invoke-Item -Times 0 -Exactly
    }

    It 'asks first, showing to whom it goes, and then mails only the visible lines to the person responsible' {
        InModuleScope PSBar -Parameters @{ State = $state } { Send-PSBarUiOrder -State $State }

        Should -Invoke -ModuleName PSBar -CommandName Show-PSBarUiQuestion -Times 1 -Exactly -ParameterFilter { ($Text -like '*bestellingen@bar.lab*') -and ($Text -like '*Regels: 1*') }
        Should -Invoke -ModuleName PSBar -CommandName Send-PSBarOrderProposal -ParameterFilter { ($InputObject.Product -eq 'Cola') -and -not $ToSupplier }
        Should -Invoke -ModuleName PSBar -CommandName Send-PSBarOrderProposal -Times 0 -Exactly -ParameterFilter { $InputObject.Product -eq 'Bier' }
    }

    It 'mails nothing when the user answers No' {
        Mock -ModuleName PSBar -CommandName Show-PSBarUiQuestion -MockWith { $false }

        InModuleScope PSBar -Parameters @{ State = $state } { Send-PSBarUiOrder -State $State }

        Should -Invoke -ModuleName PSBar -CommandName Send-PSBarOrderProposal -Times 0 -Exactly
    }

    It 'neither exports nor mails without visible lines' {
        $state.SupplierBox = [PSCustomObject]@{ SelectedItem = 'Onbekend' }

        InModuleScope PSBar -Parameters @{ State = $state } { Export-PSBarUiOrder -State $State; Send-PSBarUiOrder -State $State }

        Should -Invoke -ModuleName PSBar -CommandName Export-PSBarOrderProposal -Times 0 -Exactly
        Should -Invoke -ModuleName PSBar -CommandName Show-PSBarUiQuestion -Times 0 -Exactly
        Should -Invoke -ModuleName PSBar -CommandName Show-PSBarUiMessage -Times 2 -Exactly
    }
}

# Builds real WinForms controls, without showing them: only on Windows.
Describe 'The tables of Voorraad and Bestellen' -Skip:([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
    BeforeAll {
        InModuleScope PSBar { Import-PSBarUiAssembly }
    }

    BeforeEach {
        $form = New-Object -TypeName System.Windows.Forms.Form
        $form.Tag = @{ HostRole = 'Central'; LastAction = $null }
    }

    AfterEach {
        $form.Dispose()
    }

    It 'colours the stock lines, and filters on location and below minimum with filter buttons' {
        $page = InModuleScope PSBar -Parameters @{ Form = $form } { New-PSBarStockTab -Form $Form }
        $state = $page.Tag
        $state.Lines = @(
            (New-StockLine -Location 'Cafetaria' -Product 'Cola' -CurrentStock 20),
            (New-StockLine -Location 'Cafetaria' -Product 'Water' -CurrentStock 5 -BelowMinimum $true),
            (New-StockLine -Location 'Afdelingsbar' -Product 'Chips' -CurrentStock $null -BelowMinimum $null)
        )
        InModuleScope PSBar -Parameters @{ State = $state } {
            Set-PSBarUiSegmentOption -Segment $State.LocationFilter -Option @(Get-PSBarUiFilterOption -Value @($State.Lines | ForEach-Object { $_.Location }))
            Show-PSBarStockGrid -State $State
        }

        $grid = $state.Grid
        $grid.Columns['Location'].Visible | Should -BeTrue
        $grid.Rows.Count | Should -Be 3
        $grid.Rows[1].DefaultCellStyle.BackColor.ToArgb() | Should -Be (InModuleScope PSBar { Get-PSBarUiColor -Name Danger }).ToArgb()
        $grid.Rows[2].DefaultCellStyle.BackColor.ToArgb() | Should -Be (InModuleScope PSBar { Get-PSBarUiColor -Name Neutral }).ToArgb()
        $grid.Rows[2].Cells['CurrentStock'].Value | Should -Be '?'
        @($state.LocationFilter.Controls | ForEach-Object { $_.Text }) | Should -Be @('Alle', 'Afdelingsbar', 'Cafetaria')
        $page.Controls.Find('SummaryBelow', $true)[0].Text | Should -Be '1'

        # A click on a filter button shows the table again.
        InModuleScope PSBar -Parameters @{ State = $state } { Select-PSBarUiSegment -Segment $State.BelowFilter -Value 'Onder minimum' }
        $grid.Rows.Count | Should -Be 1
        $grid.Rows[0].Cells['Product'].Value | Should -Be 'Water'
        # The figures still count every line.
        $page.Controls.Find('SummaryProducts', $true)[0].Text | Should -Be '3'

        InModuleScope PSBar -Parameters @{ State = $state } {
            Select-PSBarUiSegment -Segment $State.BelowFilter -Value 'Alles'
            Select-PSBarUiSegment -Segment $State.LocationFilter -Value 'Afdelingsbar'
        }
        $grid.Rows.Count | Should -Be 1
        $grid.Rows[0].Cells['Product'].Value | Should -Be 'Chips'
    }

    It 'has no location filter and no location column on a bar location' {
        $form.Tag['HostRole'] = 'Endpoint'

        $page = InModuleScope PSBar -Parameters @{ Form = $form } { New-PSBarStockTab -Form $Form }

        $page.Tag.ContainsKey('LocationFilter') | Should -BeFalse
        $page.Tag.BelowFilter | Should -Not -BeNullOrEmpty
        $page.Tag.Grid.Columns['Location'].Visible | Should -BeFalse
    }

    It 'shows the column Activiteiten only when the lines have PlannedActivities' {
        $page = InModuleScope PSBar -Parameters @{ Form = $form } { New-PSBarOrderTab -Form $Form }
        $state = $page.Tag

        $state.Lines = @(New-OrderLine)
        InModuleScope PSBar -Parameters @{ State = $state } { Show-PSBarOrderGrid -State $State }
        $state.Grid.Columns['PlannedActivities'].Visible | Should -BeFalse

        $state.Lines = @(New-OrderLine -WithActivities)
        InModuleScope PSBar -Parameters @{ State = $state } { Show-PSBarOrderGrid -State $State }
        $state.Grid.Columns['PlannedActivities'].Visible | Should -BeTrue
        $state.Grid.Rows[0].Cells['PlannedActivities'].Value | Should -Be 'Sportdag'
    }
}

# Builds real WinForms controls, without showing them: only on Windows.
Describe 'The look of the tables' -Skip:([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
    BeforeAll {
        InModuleScope PSBar { Import-PSBarUiAssembly }
    }

    It 'gives headers that wrap and grow instead of being cut off, and no sorting on text' {
        $grid = New-Object -TypeName System.Windows.Forms.DataGridView
        try {
            InModuleScope PSBar -Parameters @{ Grid = $grid } {
                Set-PSBarUiGridStyle -Grid $Grid -FontSize 12 -RowHeight 34
                Add-PSBarUiGridColumn -Grid $Grid -Name 'Product' -Header 'Product' -Weight 30 -MinimumWidth 180
                Add-PSBarUiGridColumn -Grid $Grid -Name 'CurrentStock' -Header 'Voorraad' -Weight 9 -Numeric
            }

            $grid.ColumnHeadersHeightSizeMode | Should -Be ([System.Windows.Forms.DataGridViewColumnHeadersHeightSizeMode]::AutoSize)
            $grid.ColumnHeadersDefaultCellStyle.WrapMode | Should -Be ([System.Windows.Forms.DataGridViewTriState]::True)
            $grid.ColumnHeadersDefaultCellStyle.Font.Bold | Should -BeTrue
            $grid.EnableHeadersVisualStyles | Should -BeFalse
            $grid.BackgroundColor.ToArgb() | Should -Be (InModuleScope PSBar { Get-PSBarUiColor -Name Surface }).ToArgb()
            $grid.BorderStyle | Should -Be ([System.Windows.Forms.BorderStyle]::None)
            $grid.Columns['Product'].MinimumWidth | Should -Be 180
            $grid.Columns['CurrentStock'].DefaultCellStyle.Alignment | Should -Be ([System.Windows.Forms.DataGridViewContentAlignment]::MiddleRight)
            @($grid.Columns | Where-Object { $_.SortMode -ne [System.Windows.Forms.DataGridViewColumnSortMode]::NotSortable }).Count | Should -Be 0
        }
        finally {
            $grid.Dispose()
        }
    }

    It 'keeps the colour of a selected row visible, as a darker shade' {
        $grid = New-Object -TypeName System.Windows.Forms.DataGridView
        try {
            $null = $grid.Columns.Add('Product', 'Product')
            $null = $grid.Rows.Add('Cola')

            InModuleScope PSBar -Parameters @{ Row = $grid.Rows[0] } { Set-PSBarUiRowColor -Row $Row -Color 'LightCoral' }

            $style = $grid.Rows[0].DefaultCellStyle
            $style.BackColor.Name | Should -Be 'LightCoral'
            $style.SelectionBackColor.R | Should -Be ([int]([System.Drawing.Color]::LightCoral.R * 0.8))
            $style.SelectionBackColor.G | Should -Be ([int]([System.Drawing.Color]::LightCoral.G * 0.8))
        }
        finally {
            $grid.Dispose()
        }
    }

    It 'selects no row after the stock is shown' {
        $form = New-Object -TypeName System.Windows.Forms.Form
        $form.Tag = @{ HostRole = 'Endpoint'; LastAction = $null }
        try {
            $page = InModuleScope PSBar -Parameters @{ Form = $form } { New-PSBarStockTab -Form $Form }
            $page.Tag.Lines = @((New-StockLine -Product 'Cola'), (New-StockLine -Product 'Water' -CurrentStock 5 -BelowMinimum $true))

            InModuleScope PSBar -Parameters @{ State = $page.Tag } { Show-PSBarStockGrid -State $State }

            $page.Tag.Grid.SelectedRows.Count | Should -Be 0
        }
        finally {
            $form.Dispose()
        }
    }
}
