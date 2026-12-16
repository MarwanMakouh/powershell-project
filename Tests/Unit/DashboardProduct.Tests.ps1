BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

    function New-StockLine {
        param ([string]$Location = 'Cafetaria', [string]$Product = 'Cola', $CurrentStock = 20, $BelowMinimum = $false)
        [PSCustomObject]@{
            PSTypeName = 'PSBar.Stock'; Location = $Location; Product = $Product; Category = 'Frisdrank'
            LastCountUtc = '2026-12-14T09:30:00Z'; LastCountQuantity = 18; DeliveredSince = 2
            CurrentStock = $CurrentStock; MinStock = 12; BelowMinimum = $BelowMinimum
        }
    }
}

Describe 'Test-PSBarUiSearchMatch' {
    It 'is <Expected> for "<Text>" and the search "<Search>"' -ForEach @(
        @{ Text = 'Coca-Cola Zero'; Search = 'cola'; Expected = $true }
        @{ Text = 'Coca-Cola Zero'; Search = '  ZERO '; Expected = $true }
        @{ Text = 'Spa Blauw'; Search = 'cola'; Expected = $false }
        @{ Text = 'Spa Blauw'; Search = ''; Expected = $true }
        @{ Text = ''; Search = 'x'; Expected = $false }
    ) {
        InModuleScope PSBar -Parameters @{ Text = $Text; Search = $Search } { Test-PSBarUiSearchMatch -Text $Text -Search $Search } | Should -Be $Expected
    }
}

Describe 'ConvertFrom-PSBarProductForm' {
    It 'gives the parameters of New-PSBarProduct for a right form, without spaces around the name' {
        $check = InModuleScope PSBar {
            ConvertFrom-PSBarProductForm -Name '  Leffe Blond 33cl ' -Category 'Bier' -Supplier 'Brouwerij Het Anker' -PackSize '24' -MinStock '48' -AllowedCategory 'Bier', 'Water'
        }
        $check.IsValid | Should -BeTrue
        $check.Errors.Count | Should -Be 0
        $check.Parameter.Name | Should -Be 'Leffe Blond 33cl'
        $check.Parameter.Category | Should -Be 'Bier'
        $check.Parameter.Supplier | Should -Be 'Brouwerij Het Anker'
        $check.Parameter.PackSize | Should -Be 24
        $check.Parameter.MinStock | Should -Be 48
    }

    It 'leaves out the supplier for (geen) and for nothing' {
        foreach ($supplier in '(geen)', '') {
            $check = InModuleScope PSBar -Parameters @{ Supplier = $supplier } {
                ConvertFrom-PSBarProductForm -Name 'Spa Rood' -Category 'Water' -Supplier $Supplier -PackSize '6' -MinStock '0'
            }
            $check.IsValid | Should -BeTrue
            $check.Parameter.ContainsKey('Supplier') | Should -BeFalse
        }
    }

    It 'refuses <Field> with "<Reason>"' -ForEach @(
        @{ Field = 'Name'; Name = 'L'; Category = 'Bier'; Pack = '1'; Min = '0'; Reason = 'Geef een naam van minstens 2 tekens.' }
        @{ Field = 'Name'; Name = ('x' * 61); Category = 'Bier'; Pack = '1'; Min = '0'; Reason = 'De naam mag hoogstens 60 tekens hebben.' }
        @{ Field = 'Category'; Name = 'Cola'; Category = ''; Pack = '1'; Min = '0'; Reason = 'Kies een categorie.' }
        @{ Field = 'Category'; Name = 'Cola'; Category = 'Snoep'; Pack = '1'; Min = '0'; Reason = 'Deze categorie staat niet in de configuratie.' }
        @{ Field = 'PackSize'; Name = 'Cola'; Category = 'Bier'; Pack = '0'; Min = '0'; Reason = 'Kies een heel aantal van 1 tot 100.' }
        @{ Field = 'PackSize'; Name = 'Cola'; Category = 'Bier'; Pack = '2,5'; Min = '0'; Reason = 'Kies een heel aantal van 1 tot 100.' }
        @{ Field = 'MinStock'; Name = 'Cola'; Category = 'Bier'; Pack = '1'; Min = '2000'; Reason = 'Kies een heel aantal van 0 tot 1000.' }
        @{ Field = 'MinStock'; Name = 'Cola'; Category = 'Bier'; Pack = '1'; Min = '-1'; Reason = 'Kies een heel aantal van 0 tot 1000.' }
    ) {
        $check = InModuleScope PSBar -Parameters @{ Name = $Name; Category = $Category; Pack = $Pack; Min = $Min } {
            ConvertFrom-PSBarProductForm -Name $Name -Category $Category -PackSize $Pack -MinStock $Min -AllowedCategory 'Bier', 'Water'
        }
        $check.IsValid | Should -BeFalse
        $check.Parameter | Should -BeNullOrEmpty
        $check.Errors[$Field] | Should -Be $Reason
    }
}

# Builds real WinForms controls, without showing them: only on Windows.
Describe 'Search and Nieuw product on the dashboard' -Skip:([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
    BeforeAll {
        InModuleScope PSBar { Import-PSBarUiAssembly }
    }

    BeforeEach {
        $form = New-Object -TypeName System.Windows.Forms.Form
        $form.Tag = @{ HostRole = 'Central'; LastAction = $null; Role = @('Teller', 'Manager') }
    }

    AfterEach {
        $form.Dispose()
    }

    It 'filters the stock on the product with the search text' {
        $page = InModuleScope PSBar -Parameters @{ Form = $form } { New-PSBarStockTab -Form $Form }
        $state = $page.Tag
        $state.Lines = @((New-StockLine -Product 'Cola'), (New-StockLine -Product 'Coca-Cola Zero'), (New-StockLine -Product 'Spa Blauw'))
        $state.Search = 'cola'

        InModuleScope PSBar -Parameters @{ State = $state } { Show-PSBarStockGrid -State $State }

        @($state.Grid.Rows | ForEach-Object { $_.Cells['Product'].Value }) | Should -Be @('Cola', 'Coca-Cola Zero')
    }

    It 'filters the order lines that are shown, exported and mailed' {
        $state = @{
            Lines       = @([PSCustomObject]@{ Supplier = 'A'; Location = 'X'; Product = 'Cola' }, [PSCustomObject]@{ Supplier = 'A'; Location = 'X'; Product = 'Spa' })
            SupplierBox = [PSCustomObject]@{ SelectedItem = 'Alle' }
            LocationBox = [PSCustomObject]@{ SelectedItem = 'Alle' }
            Search      = 'SPA'
        }
        @(InModuleScope PSBar -Parameters @{ State = $state } { Get-PSBarUiOrderLine -State $State } | ForEach-Object { $_.Product }) | Should -Be @('Spa')
    }

    It 'filters the rows of Tellen on the product, together with the category' {
        $page = InModuleScope PSBar -Parameters @{ Form = $form } { New-PSBarCountTab -Form $Form }
        $grid = $page.Controls['CountGrid']
        $null = $grid.Rows.Add('Cola', 'Frisdrank', '10', '')
        $null = $grid.Rows.Add('Spa', 'Water', '5', '')
        $page.Tag.Search = 'sp'

        InModuleScope PSBar -Parameters @{ Tag = $page.Tag } { & $Tag.OnSearch $Tag }

        @($grid.Rows | Where-Object { $_.Visible } | ForEach-Object { $_.Cells['Product'].Value }) | Should -Be @('Spa')
    }

    It 'shows the search field only on a tab that can be searched, with the text of that tab' {
        $tabControl = New-Object -TypeName System.Windows.Forms.TabControl
        try {
            $countPage = InModuleScope PSBar -Parameters @{ Form = $form } { New-PSBarCountTab -Form $Form }
            $statusPage = New-Object -TypeName System.Windows.Forms.TabPage
            $statusPage.Text = 'Status'
            $statusPage.Tag = @{ OnFirstShow = $null }
            $tabControl.TabPages.Add($countPage)
            $tabControl.TabPages.Add($statusPage)
            $tabControl.SelectedIndex = 0
            $countPage.Tag.Search = 'cola'
            $topBar = InModuleScope PSBar -Parameters @{ TabControl = $tabControl } {
                $bar = New-PSBarUiTopBar
                $null = New-PSBarUiNavigation -TabControl $TabControl -TopBar $bar
                $bar
            }
            $search = $topBar.Controls['TopBarSearch']
            $search.Visible | Should -BeTrue
            $search.Text | Should -Be 'cola'

            $tabControl.SelectedIndex = 1
            InModuleScope PSBar -Parameters @{ TabControl = $tabControl } { Update-PSBarUiNavigation -TabControl $TabControl }
            $search.Visible | Should -BeFalse
            $countPage.Tag.Search | Should -Be 'cola'
        }
        finally {
            $tabControl.Dispose()
        }
    }

    It 'has + Nieuw product only on the central host for a Manager' {
        $page = InModuleScope PSBar -Parameters @{ Form = $form } { New-PSBarStockTab -Form $Form }
        $page.Controls.Find('StockNewProduct', $true).Count | Should -Be 1
        $page.Tag.ProductPanel.Visible | Should -BeFalse
        $page.Tag.ProductPanel.Dock | Should -Be ([System.Windows.Forms.DockStyle]::Right)

        $form.Tag['Role'] = @('Teller')
        $page = InModuleScope PSBar -Parameters @{ Form = $form } { New-PSBarStockTab -Form $Form }
        $page.Controls.Find('StockNewProduct', $true).Count | Should -Be 0

        $form.Tag['Role'] = @('Teller', 'Manager')
        $form.Tag['HostRole'] = 'Endpoint'
        $page = InModuleScope PSBar -Parameters @{ Form = $form } { New-PSBarStockTab -Form $Form }
        $page.Controls.Find('StockNewProduct', $true).Count | Should -Be 0
    }

    Context 'The panel Nieuw product' {
        BeforeEach {
            $page = InModuleScope PSBar -Parameters @{ Form = $form } { New-PSBarStockTab -Form $Form }
            $state = $page.Tag
            $panel = $state.ProductPanel
            $captured = @{ OnComplete = $null; Context = $null; ArgumentList = $null }
            Mock -ModuleName PSBar -CommandName Invoke-PSBarUiBackground -MockWith {
                $captured.OnComplete = $OnComplete; $captured.Context = $Context; $captured.ArgumentList = $ArgumentList
            }
            Mock -ModuleName PSBar -CommandName Show-PSBarUiError -MockWith { }
            Mock -ModuleName PSBar -CommandName Import-PSBarStockGrid -MockWith { }

            # Open it: the categories and suppliers come from the background.
            InModuleScope PSBar -Parameters @{ State = $state } { Show-PSBarProductPanel -State $State }
            & $captured.OnComplete @([PSCustomObject]@{ Categories = @('Bier', 'Water'); Suppliers = @('Spadel', 'Brouwerij Het Anker') }) $null $captured.Context
        }

        It 'opens with the lists filled, defaults, the table disabled and Toevoegen grey' {
            $panel.Visible | Should -BeTrue
            $state.Grid.Enabled | Should -BeFalse
            @($panel.Controls['ProductCategory'].Items) | Should -Be @('Bier', 'Water')
            @($panel.Controls['ProductSupplier'].Items) | Should -Be @('(geen)', 'Brouwerij Het Anker', 'Spadel')
            $panel.Controls['ProductPackSize'].Text | Should -Be '1'
            $panel.Controls['ProductMinStock'].Text | Should -Be '0'
            # An empty name is not shown as an error yet, but Toevoegen is grey.
            $panel.Controls['ProductNameMessage'].Text | Should -Be '2 tot 60 tekens'
            $panel.Controls['ProductButtons'].Controls['ProductAdd'].Enabled | Should -BeFalse
        }

        It 'shows the reason of a wrong field in red, and enables Toevoegen when every field is right' {
            $panel.Controls['ProductName'].Text = 'Leffe Blond 33cl'
            $panel.Controls['ProductMinStock'].Text = '2000'

            $panel.Controls['ProductMinStockMessage'].Text | Should -Be 'Kies een heel aantal van 0 tot 1000.'
            $panel.Controls['ProductMinStockMessage'].ForeColor.ToArgb() | Should -Be (InModuleScope PSBar { Get-PSBarUiColor -Name DangerText }).ToArgb()
            $panel.Controls['ProductButtons'].Controls['ProductAdd'].Enabled | Should -BeFalse

            $panel.Controls['ProductMinStock'].Text = '48'
            $panel.Controls['ProductMinStockMessage'].Text | Should -Be '0 tot 1000'
            $panel.Controls['ProductButtons'].Controls['ProductAdd'].Enabled | Should -BeTrue
            $preview = $panel.Controls['ProductPreview'].Text
            $preview | Should -Match 'Leffe Blond 33cl'
            $preview | Should -Match 'Bier'
            $preview | Should -Match 'per 1 stuks'
            $preview | Should -Match 'minimum 48'
        }

        It 'adds the product with New-PSBarProduct, closes the panel and reads the stock again' {
            $panel.Controls['ProductName'].Text = 'Leffe Blond 33cl'
            $panel.Controls['ProductSupplier'].SelectedItem = 'Spadel'
            $panel.Controls['ProductPackSize'].Text = '24'

            InModuleScope PSBar -Parameters @{ State = $state } { Add-PSBarUiProduct -State $State }

            $parameter = @($captured.ArgumentList)[0]
            $parameter.Name | Should -Be 'Leffe Blond 33cl'
            $parameter.Category | Should -Be 'Bier'
            $parameter.Supplier | Should -Be 'Spadel'
            $parameter.PackSize | Should -Be 24

            & $captured.OnComplete @() $null $captured.Context

            $panel.Visible | Should -BeFalse
            $state.Grid.Enabled | Should -BeTrue
            Should -Invoke -ModuleName PSBar -CommandName Import-PSBarStockGrid -Times 1 -Exactly
        }

        It 'keeps the panel open with what was typed when New-PSBarProduct fails' {
            $panel.Controls['ProductName'].Text = 'Cola'
            InModuleScope PSBar -Parameters @{ State = $state } { Add-PSBarUiProduct -State $State }
            $failure = New-Object -TypeName System.Management.Automation.ErrorRecord -ArgumentList ([Exception]'A product named Cola already exists.'), 'Test', 'NotSpecified', $null

            & $captured.OnComplete @() $failure $captured.Context

            Should -Invoke -ModuleName PSBar -CommandName Show-PSBarUiError -Times 1 -Exactly
            $panel.Visible | Should -BeTrue
            $panel.Controls['ProductName'].Text | Should -Be 'Cola'
            Should -Invoke -ModuleName PSBar -CommandName Import-PSBarStockGrid -Times 0 -Exactly
        }

        It 'closes without adding with Annuleren' {
            InModuleScope PSBar -Parameters @{ State = $state } { Hide-PSBarProductPanel -State $State }
            $panel.Visible | Should -BeFalse
            $state.Grid.Enabled | Should -BeTrue
            $state.NewProductButton.Enabled | Should -BeTrue
        }
    }
}
