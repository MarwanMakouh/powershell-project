BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

    $demoFolder  = Join-Path -Path $repoRoot -ChildPath 'PSBar\Data\demo'
    $supplierCsv = Join-Path -Path $demoFolder -ChildPath 'suppliers.csv'
    $productCsv  = Join-Path -Path $demoFolder -ChildPath 'products.csv'
    $examplePath = Join-Path -Path $repoRoot -ChildPath 'Config\PSBar.config.example.psd1'

    $endpoints = @(
        @{ HostName = 'PSBAR-CAFE'; LocationName = 'Cafetaria' }
        @{ HostName = 'PSBAR-AFD1'; LocationName = 'Afdelingsbar' }
    )
}

Describe 'Initialize-PSBarCentral' {
    BeforeAll {
        # The configuration is written under $env:ProgramData: point it to TestDrive.
        $savedProgramData = $env:ProgramData
        $savedConfigVar   = $env:PSBAR_CONFIG
        $env:PSBAR_CONFIG = $null
    }

    AfterAll {
        $env:ProgramData  = $savedProgramData
        $env:PSBAR_CONFIG = $savedConfigVar
        InModuleScope PSBar { $script:PSBarConfig = $null }
    }

    BeforeEach {
        # A fresh folder per test, so no test sees the file of another one.
        $programData = Join-Path -Path $TestDrive -ChildPath ('ProgramData-' + [guid]::NewGuid().ToString('N'))
        $null = New-Item -Path $programData -ItemType Directory
        $env:ProgramData = $programData
        $configFile = Join-Path -Path $programData -ChildPath 'PSBar\PSBar.config.psd1'

        # No real administrator check, event log, SQLite or AD groups.
        Mock -ModuleName PSBar -CommandName Test-PSBarAdministrator -MockWith { $true }
        Mock -ModuleName PSBar -CommandName Assert-PSBarSqliteAvailable -MockWith { }
        Mock -ModuleName PSBar -CommandName Write-PSBarEventLogEntry -MockWith { }
        Mock -ModuleName PSBar -CommandName Test-PSBarPermission -MockWith { $true }
        Mock -ModuleName PSBar -CommandName Register-PSBarEventSource -MockWith {
            [PSCustomObject]@{ Source = $Source; LogName = 'Application'; Created = $true }
        }
        Mock -ModuleName PSBar -CommandName Initialize-PSBarDatabase -MockWith {
            [PSCustomObject]@{ Path = 'C:\PSBarTest\psbar.db'; SchemaVersion = 2; Created = $true; AppliedMigrations = @() }
        }

        # Database queries: no existing names, and fixed counts for the summary.
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -MockWith { }
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -eq 'SELECT COUNT(*) FROM Supplier;' } -MockWith { 3 }
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -eq 'SELECT COUNT(*) FROM Product;' } -MockWith { 37 }

        # The real cmdlets write to the database; here they only echo the name.
        Mock -ModuleName PSBar -CommandName New-PSBarSupplier -MockWith { [PSCustomObject]@{ Name = $Name } }
        Mock -ModuleName PSBar -CommandName New-PSBarProduct -RemoveParameterValidation 'Category' -MockWith {
            [PSCustomObject]@{ Name = $Name; Category = $Category; Supplier = $Supplier }
        }
    }

    Context 'checks' {
        It 'refuses to run without administrator rights and changes nothing' {
            Mock -ModuleName PSBar -CommandName Test-PSBarAdministrator -MockWith { $false }

            { Initialize-PSBarCentral -Endpoints $endpoints } | Should -Throw -ExpectedMessage '*administrator*'

            Test-Path -Path $configFile | Should -BeFalse
            Should -Invoke -ModuleName PSBar -CommandName Initialize-PSBarDatabase -Times 0 -Exactly
        }

        It 'rejects an endpoint without a LocationName' {
            { Initialize-PSBarCentral -Endpoints @(@{ HostName = 'PSBAR-CAFE' }) } |
                Should -Throw -ExpectedMessage '*LocationName*'
        }

        It 'rejects the same host name twice and writes nothing' {
            $double = @(
                @{ HostName = 'PSBAR-CAFE'; LocationName = 'Cafetaria' }
                @{ HostName = 'PSBAR-CAFE'; LocationName = 'Tweede cafetaria' }
            )
            { Initialize-PSBarCentral -Endpoints $double } | Should -Throw -ExpectedMessage '*more than once*'
            Test-Path -Path $configFile | Should -BeFalse
        }
    }

    Context 'configuration file' {
        It 'writes a valid configuration with HostRole Central, the endpoints and the roles' {
            $result = Initialize-PSBarCentral -Endpoints $endpoints

            $result.Configuration | Should -Be 'Created'
            Test-Path -Path $configFile -PathType Leaf | Should -BeTrue

            $config = Import-PowerShellDataFile -Path $configFile
            $config.HostRole | Should -Be 'Central'
            $config.Endpoints.Count | Should -Be 2
            $config.Endpoints[0].HostName | Should -Be 'PSBAR-CAFE'
            $config.Endpoints[1].LocationName | Should -Be 'Afdelingsbar'
            $config.Roles.Teller | Should -Be 'BAR\PSBar-Tellers'
            $config.Roles.Manager | Should -Be 'BAR\PSBar-Managers'
            $config.Roles.Admin | Should -Be 'BAR\PSBar-Admins'
            # Stored as written, not expanded.
            $config.DataPath | Should -Be '%ProgramData%\PSBar\data'

            InModuleScope PSBar -Parameters @{ ConfigFile = $configFile } {
                Test-PSBarConfig -Config (Import-PowerShellDataFile -Path $ConfigFile) | Should -BeTrue
            }
        }

        It 'stores the given AD groups, also more than one per role' {
            $null = Initialize-PSBarCentral -Endpoints $endpoints -ManagerGroup 'BAR\PSBar-Managers', 'BAR\Bar-Leiding' -AdminGroup 'BAR\IT'

            $config = Import-PowerShellDataFile -Path $configFile
            @($config.Roles.Manager) | Should -Be @('BAR\PSBar-Managers', 'BAR\Bar-Leiding')
            $config.Roles.Admin | Should -Be 'BAR\IT'
        }

        It 'leaves an identical configuration alone on a second run' {
            $null = Initialize-PSBarCentral -Endpoints $endpoints
            $before = Get-Content -Path $configFile -Raw

            $result = Initialize-PSBarCentral -Endpoints $endpoints

            $result.Configuration | Should -Be 'Unchanged'
            # The header holds the time of writing, so equal text means not rewritten.
            Get-Content -Path $configFile -Raw | Should -BeExactly $before
            Test-Path -Path "$configFile.bak" | Should -BeFalse
        }

        It 'stops when a different configuration exists and -Force is not given' {
            $null = Initialize-PSBarCentral -Endpoints $endpoints

            { Initialize-PSBarCentral -Endpoints @($endpoints[0]) } | Should -Throw -ExpectedMessage '*-Force*'

            (Import-PowerShellDataFile -Path $configFile).Endpoints.Count | Should -Be 2
            Test-Path -Path "$configFile.bak" | Should -BeFalse
        }

        It 'replaces a different configuration with -Force and keeps the old one as .bak' {
            $null = Initialize-PSBarCentral -Endpoints $endpoints

            $result = Initialize-PSBarCentral -Endpoints @($endpoints[0]) -Force

            $result.Configuration | Should -Be 'Replaced'
            (Import-PowerShellDataFile -Path $configFile).Endpoints.Count | Should -Be 1
            (Import-PowerShellDataFile -Path "$configFile.bak").Endpoints.Count | Should -Be 2
        }

        It 'changes nothing with -WhatIf' {
            $result = Initialize-PSBarCentral -Endpoints $endpoints -SupplierCsv $supplierCsv -WhatIf

            $result | Should -BeNullOrEmpty
            Test-Path -Path $configFile | Should -BeFalse
            Should -Invoke -ModuleName PSBar -CommandName Register-PSBarEventSource -Times 0 -Exactly
            Should -Invoke -ModuleName PSBar -CommandName Initialize-PSBarDatabase -Times 0 -Exactly
            Should -Invoke -ModuleName PSBar -CommandName New-PSBarSupplier -Times 0 -Exactly
        }
    }

    Context 'event log and database' {
        It 'registers the event source from the configuration and initializes the database' {
            $result = Initialize-PSBarCentral -Endpoints $endpoints

            Should -Invoke -ModuleName PSBar -CommandName Register-PSBarEventSource -Times 1 -Exactly -ParameterFilter { $Source -eq 'PSBar' }
            Should -Invoke -ModuleName PSBar -CommandName Initialize-PSBarDatabase -Times 1 -Exactly
            $result.EventLogSource | Should -Be 'PSBar'
        }
    }

    Context 'loading the CSV files' {
        It 'loads the demo suppliers and products through the existing cmdlets' {
            $result = Initialize-PSBarCentral -Endpoints $endpoints -SupplierCsv $supplierCsv -ProductCsv $productCsv

            Should -Invoke -ModuleName PSBar -CommandName New-PSBarSupplier -Times 3 -Exactly
            Should -Invoke -ModuleName PSBar -CommandName New-PSBarProduct -Times 37 -Exactly
            Should -Invoke -ModuleName PSBar -CommandName New-PSBarProduct -Times 1 -Exactly -ParameterFilter {
                ($Name -eq 'Kroonpils 25cl') -and ($Category -eq 'Bier') -and ($Supplier -eq 'Drankenhandel De Kroon') -and
                ($PackSize -eq 24) -and ($MinStock -eq 96)
            }
            $result.SuppliersAdded | Should -Be 3
            $result.ProductsAdded | Should -Be 37
        }

        It 'skips names that already exist, regardless of upper or lower case' {
            Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -eq 'SELECT Name FROM Supplier;' } -MockWith {
                [PSCustomObject]@{ Name = 'drankenhandel de kroon' }
            }

            $result = Initialize-PSBarCentral -Endpoints $endpoints -SupplierCsv $supplierCsv

            Should -Invoke -ModuleName PSBar -CommandName New-PSBarSupplier -Times 2 -Exactly
            Should -Invoke -ModuleName PSBar -CommandName New-PSBarSupplier -Times 0 -Exactly -ParameterFilter { $Name -eq 'Drankenhandel De Kroon' }
            $result.SuppliersAdded | Should -Be 2
        }

        It 'stops with a clear message when a required column is missing' {
            $badCsv = Join-Path -Path $TestDrive -ChildPath 'bad-products.csv'
            Set-Content -Path $badCsv -Value @('Name,Supplier', 'Testbier,Drankenhandel De Kroon')

            { Initialize-PSBarCentral -Endpoints $endpoints -ProductCsv $badCsv } |
                Should -Throw -ExpectedMessage '*Category*'
            Should -Invoke -ModuleName PSBar -CommandName New-PSBarProduct -Times 0 -Exactly
        }

        It 'skips the import with a warning without the Manager role, but sets up the rest' {
            Mock -ModuleName PSBar -CommandName Test-PSBarPermission -MockWith { $false }

            $result = Initialize-PSBarCentral -Endpoints $endpoints -SupplierCsv $supplierCsv -ProductCsv $productCsv `
                -WarningVariable warnings -WarningAction SilentlyContinue

            $warningText = $warnings -join ' '
            $warningText | Should -BeLike '*Manager role*'
            # Names the way out for a manager without administrator rights.
            $warningText | Should -BeLike "*Import-Csv -Path '$supplierCsv' | New-PSBarSupplier*"
            $warningText | Should -BeLike "*Import-Csv -Path '$productCsv' | New-PSBarProduct*"
            Should -Invoke -ModuleName PSBar -CommandName New-PSBarSupplier -Times 0 -Exactly
            Should -Invoke -ModuleName PSBar -CommandName New-PSBarProduct -Times 0 -Exactly
            Test-Path -Path $configFile -PathType Leaf | Should -BeTrue
            $result.SuppliersAdded | Should -Be 0
        }
    }

    Context 'summary' {
        It 'returns the paths, the schema version and the counts' {
            $result = Initialize-PSBarCentral -Endpoints $endpoints

            $result.PSObject.TypeNames | Should -Contain 'PSBar.CentralSetupResult'
            $result.ConfigPath | Should -Be $configFile
            $result.DatabasePath | Should -Be 'C:\PSBarTest\psbar.db'
            $result.SchemaVersion | Should -Be 2
            $result.Suppliers | Should -Be 3
            $result.Products | Should -Be 37
        }
    }
}

Describe 'Demo catalog' {
    BeforeAll {
        $suppliers = @(Import-Csv -Path $supplierCsv)
        $products  = @(Import-Csv -Path $productCsv)
        $categories = (Import-PowerShellDataFile -Path $examplePath).Categories
    }

    It 'has three suppliers with the expected columns' {
        $suppliers.Count | Should -Be 3
        @($suppliers[0].PSObject.Properties.Name) | Should -Be @('Name', 'Email', 'LeadTimeDays', 'ReviewDays')
    }

    It 'has 37 products with the expected columns' {
        $products.Count | Should -Be 37
        @($products[0].PSObject.Properties.Name) | Should -Be @('Name', 'Category', 'Supplier', 'PackSize', 'MinStock')
    }

    It 'has <Count> product(s) in category <Category>' -ForEach @(
        @{ Category = 'Chips'; Count = 3 }
        @{ Category = 'Chocolade'; Count = 10 }
        @{ Category = 'Bier'; Count = 15 }
        @{ Category = 'Wijn'; Count = 3 }
        @{ Category = 'Water'; Count = 2 }
        @{ Category = 'Frisdrank'; Count = 4 }
    ) {
        @($products | Where-Object { $_.Category -eq $Category }).Count | Should -Be $Count
    }

    It 'has five alcohol-free beers' {
        @($products | Where-Object { ($_.Category -eq 'Bier') -and ($_.Name -like '* 0.0 *') }).Count | Should -Be 5
    }

    It 'uses only categories of the default configuration' {
        foreach ($product in $products) {
            $categories | Should -Contain $product.Category
        }
    }

    It 'refers only to suppliers in suppliers.csv' {
        foreach ($product in $products) {
            $suppliers.Name | Should -Contain $product.Supplier
        }
    }

    It 'has unique names' {
        @($suppliers.Name | Sort-Object -Unique).Count | Should -Be $suppliers.Count
        @($products.Name | Sort-Object -Unique).Count | Should -Be $products.Count
    }

    It 'has values that New-PSBarSupplier and New-PSBarProduct accept' {
        foreach ($supplier in $suppliers) {
            $supplier.Name.Length | Should -BeIn (2..60)
            ([System.Net.Mail.MailAddress]$supplier.Email).Address | Should -Be $supplier.Email
            [int]$supplier.LeadTimeDays | Should -BeIn (0..60)
            [int]$supplier.ReviewDays | Should -BeIn (1..60)
        }
        foreach ($product in $products) {
            $product.Name.Length | Should -BeIn (2..60)
            [int]$product.PackSize | Should -BeIn (1..100)
            [int]$product.MinStock | Should -BeIn (0..1000)
        }
    }

    It 'contains only ASCII characters' {
        foreach ($file in @($supplierCsv, $productCsv)) {
            $nonAscii = @([System.IO.File]::ReadAllBytes($file) | Where-Object { $_ -gt 127 })
            $nonAscii.Count | Should -Be 0
        }
    }
}
