BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

    # One row of the grid, as the tab Tellen gives it.
    function New-TestRow {
        param ([string]$ProductName = 'Cola', $Text)
        [PSCustomObject]@{ ProductName = $ProductName; Text = $Text }
    }
}

Describe 'ConvertFrom-PSBarCountGrid' {
    It 'skips an empty text, $null and only spaces' {
        $rows = @((New-TestRow -Text ''), (New-TestRow -ProductName 'Water' -Text $null), (New-TestRow -ProductName 'Chips' -Text '   '))

        $result = InModuleScope PSBar -Parameters @{ Rows = $rows } { ConvertFrom-PSBarCountGrid -Row $Rows }

        @($result.Valid).Count | Should -Be 0
        @($result.Invalid).Count | Should -Be 0
    }

    It 'turns "12" into the whole number 12' {
        $result = InModuleScope PSBar -Parameters @{ Rows = @(New-TestRow -Text '12') } { ConvertFrom-PSBarCountGrid -Row $Rows }

        @($result.Valid).Count | Should -Be 1
        $result.Valid[0].ProductName | Should -Be 'Cola'
        $result.Valid[0].Quantity | Should -Be 12
        $result.Valid[0].Quantity | Should -BeOfType [int]
    }

    It 'accepts 0' {
        $result = InModuleScope PSBar -Parameters @{ Rows = @(New-TestRow -Text '0') } { ConvertFrom-PSBarCountGrid -Row $Rows }

        $result.Valid[0].Quantity | Should -Be 0
    }

    It 'ignores spaces around a number' {
        $result = InModuleScope PSBar -Parameters @{ Rows = @(New-TestRow -Text '  7 ') } { ConvertFrom-PSBarCountGrid -Row $Rows }

        $result.Valid[0].Quantity | Should -Be 7
        @($result.Invalid).Count | Should -Be 0
    }

    It 'refuses "<Text>" with the reason "<Reason>"' -ForEach @(
        @{ Text = 'abc'; Reason = 'Dit is geen getal: vul een heel aantal van 0 of meer in.' }
        @{ Text = '-3'; Reason = 'Een aantal kan niet negatief zijn: vul 0 of meer in.' }
        @{ Text = '2,5'; Reason = 'Alleen hele aantallen: geen komma of punt.' }
        @{ Text = '2.5'; Reason = 'Alleen hele aantallen: geen komma of punt.' }
        @{ Text = '99999999999'; Reason = 'Dit getal is te groot.' }
    ) {
        $result = InModuleScope PSBar -Parameters @{ Rows = @(New-TestRow -Text $Text) } { ConvertFrom-PSBarCountGrid -Row $Rows }

        @($result.Valid).Count | Should -Be 0
        @($result.Invalid).Count | Should -Be 1
        $result.Invalid[0].ProductName | Should -Be 'Cola'
        $result.Invalid[0].Text | Should -Be $Text
        $result.Invalid[0].Reason | Should -Be $Reason
    }

    It 'splits a mixed grid into valid and invalid rows, and keeps the order' {
        $rows = @(
            (New-TestRow -ProductName 'Cola' -Text '12'),
            (New-TestRow -ProductName 'Water' -Text ''),
            (New-TestRow -ProductName 'Chips' -Text 'abc'),
            (New-TestRow -ProductName 'Bier' -Text ' 30 ')
        )

        $result = InModuleScope PSBar -Parameters @{ Rows = $rows } { ConvertFrom-PSBarCountGrid -Row $Rows }

        @($result.Valid | ForEach-Object { "$($_.ProductName)=$($_.Quantity)" }) -join ',' | Should -Be 'Cola=12,Bier=30'
        @($result.Invalid | ForEach-Object { $_.ProductName }) | Should -Be @('Chips')
    }

    It 'gives objects that New-PSBarStockCount accepts from the pipeline' {
        $command = Get-Command -Name New-PSBarStockCount
        $result = InModuleScope PSBar -Parameters @{ Rows = @(New-TestRow -Text '5') } { ConvertFrom-PSBarCountGrid -Row $Rows }

        foreach ($property in $result.Valid[0].PSObject.Properties.Name) {
            $command.Parameters[$property].Attributes.ValueFromPipelineByPropertyName | Should -Contain $true -Because "New-PSBarStockCount binds $property by property name"
        }
    }
}

# Builds real WinForms controls, without showing them: only on Windows.
Describe 'New-PSBarCountTab' -Skip:([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
    BeforeAll {
        InModuleScope PSBar { Import-PSBarUiAssembly }
    }

    It 'has the four columns, of which only Nieuwe telling can be edited, and the buttons' {
        $form = New-Object -TypeName System.Windows.Forms.Form
        try {
            $page = InModuleScope PSBar -Parameters @{ Form = $form } { New-PSBarCountTab -Form $Form }
            $grid = $page.Controls['CountGrid']

            @($grid.Columns | ForEach-Object { $_.HeaderText }) -join ',' | Should -Be 'Product,Categorie,Vorige telling,Nieuwe telling'
            @($grid.Columns | Where-Object { -not $_.ReadOnly } | ForEach-Object { $_.Name }) | Should -Be @('NewCount')
            $grid.Font.Size | Should -BeGreaterOrEqual 14
            $grid.RowTemplate.Height | Should -BeGreaterOrEqual 40
            $buttons = $page.Controls['CountButtons']
            @('SaveButton', 'DeliveryButton', 'RefreshButton' | Where-Object { $null -ne $buttons.Controls[$_] }).Count | Should -Be 3
        }
        finally {
            $form.Dispose()
        }
    }

    It 'colours a wrong cell red with the reason, and disables Opslaan until it is corrected' {
        $form = New-Object -TypeName System.Windows.Forms.Form
        try {
            $page = InModuleScope PSBar -Parameters @{ Form = $form } { New-PSBarCountTab -Form $Form }
            $grid = $page.Controls['CountGrid']
            $save = $page.Controls['CountButtons'].Controls['SaveButton']
            $null = $grid.Rows.Add('Cola', 'Frisdrank', '10', '')
            $null = $grid.Rows.Add('Water', 'Water', '-', '')
            $cell = $grid.Rows[0].Cells['NewCount']

            $valid = InModuleScope PSBar -Parameters @{ Grid = $grid; Cell = $cell } { Set-PSBarCountCellState -Grid $Grid -Cell $Cell -Text '2,5' }

            $valid | Should -BeFalse
            $cell.Style.BackColor.ToArgb() | Should -Be (InModuleScope PSBar { Get-PSBarUiColor -Name Danger }).ToArgb()
            $cell.ToolTipText | Should -Be 'Alleen hele aantallen: geen komma of punt.'
            $save.Enabled | Should -BeFalse

            $null = InModuleScope PSBar -Parameters @{ Grid = $grid; Cell = $cell } { Set-PSBarCountCellState -Grid $Grid -Cell $Cell -Text '25' }

            $cell.ToolTipText | Should -Be ''
            $save.Enabled | Should -BeTrue
        }
        finally {
            $form.Dispose()
        }
    }
}

Describe 'Save-PSBarCountGrid' -Skip:([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
    BeforeAll {
        InModuleScope PSBar { Import-PSBarUiAssembly }
    }

    BeforeEach {
        Mock -ModuleName PSBar -CommandName Show-PSBarUiMessage -MockWith { }
        Mock -ModuleName PSBar -CommandName Show-PSBarUiError -MockWith { }
        Mock -ModuleName PSBar -CommandName New-PSBarStockCount -MockWith { }
        $form = New-Object -TypeName System.Windows.Forms.Form
        $page = InModuleScope PSBar -Parameters @{ Form = $form } { New-PSBarCountTab -Form $Form }
        $grid = $page.Controls['CountGrid']
        $null = $grid.Rows.Add('Cola', 'Frisdrank', '10', '12')
        $null = $grid.Rows.Add('Water', 'Water', '-', '')
        $null = $grid.Rows.Add('Chips', 'Chips', '4', ' 3 ')
    }

    AfterEach {
        $form.Dispose()
    }

    It 'saves only the filled-in rows, confirms the number, and moves the new count to Vorige telling' {
        InModuleScope PSBar -Parameters @{ Grid = $grid; Form = $form } { Save-PSBarCountGrid -Grid $Grid -Form $Form }

        # One count from the pipeline: Cola and Chips, not the empty Water.
        Should -Invoke -ModuleName PSBar -CommandName New-PSBarStockCount -ParameterFilter { ($ProductName -eq 'Cola') -and ($Quantity -eq 12) }
        Should -Invoke -ModuleName PSBar -CommandName New-PSBarStockCount -ParameterFilter { ($ProductName -eq 'Chips') -and ($Quantity -eq 3) }
        Should -Invoke -ModuleName PSBar -CommandName New-PSBarStockCount -Times 0 -Exactly -ParameterFilter { $ProductName -eq 'Water' }
        Should -Invoke -ModuleName PSBar -CommandName Show-PSBarUiMessage -Times 1 -Exactly -ParameterFilter { $Text -like '*2 product(en) geteld*' }
        $grid.Rows[0].Cells['Previous'].Value | Should -Be '12'
        $grid.Rows[0].Cells['NewCount'].Value | Should -Be ''
        $grid.Rows[1].Cells['Previous'].Value | Should -Be '-'
    }

    It 'keeps the typed values and shows the error when New-PSBarStockCount fails' {
        Mock -ModuleName PSBar -CommandName New-PSBarStockCount -MockWith { throw 'Product Cola is not active.' }

        InModuleScope PSBar -Parameters @{ Grid = $grid; Form = $form } { Save-PSBarCountGrid -Grid $Grid -Form $Form }

        Should -Invoke -ModuleName PSBar -CommandName Show-PSBarUiError -Times 1 -Exactly -ParameterFilter { $Action -eq 'De telling opslaan' }
        $grid.Rows[0].Cells['NewCount'].Value | Should -Be '12'
        $grid.Rows[0].Cells['Previous'].Value | Should -Be '10'
    }

    It 'saves nothing and says so when nothing is filled in' {
        foreach ($row in $grid.Rows) { $row.Cells['NewCount'].Value = '' }

        InModuleScope PSBar -Parameters @{ Grid = $grid; Form = $form } { Save-PSBarCountGrid -Grid $Grid -Form $Form }

        Should -Invoke -ModuleName PSBar -CommandName New-PSBarStockCount -Times 0 -Exactly
        Should -Invoke -ModuleName PSBar -CommandName Show-PSBarUiMessage -Times 1 -Exactly -ParameterFilter { $Text -like '*niets ingevuld*' }
    }
}
