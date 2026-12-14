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

        # No real ACLs: the rights of the service account are tested in ServiceAccount.Tests.ps1,
        # those of the secrets folder in Credential.Tests.ps1.
        Mock -ModuleName PSBar -CommandName Set-PSBarSecretFolderPermission -MockWith { $true }
        # The rights of the role groups (version 1.4.0); tested in ServiceAccount.Tests.ps1.
        Mock -ModuleName PSBar -CommandName Grant-PSBarRoleAccess -MockWith { }
        # The start menu shortcut (version 1.4.0); tested in Shortcut.Tests.ps1.
        Mock -ModuleName PSBar -CommandName Set-PSBarStartMenuShortcut -MockWith { [PSCustomObject]@{ Name = $Name; Path = 'x'; Change = 'Created' } }
        # The copy itself is tested in ScheduledTask.Tests.ps1.
        Mock -ModuleName PSBar -CommandName Copy-PSBarModule -MockWith {
            [PSCustomObject]@{ Path = 'C:\Program Files\WindowsPowerShell\Modules\PSBar\0.5.0'; Version = '0.5.0'; Status = 'Installed' }
        }
        Mock -ModuleName PSBar -CommandName Grant-PSBarServiceAccess -MockWith {
            foreach ($folder in $Path) { [PSCustomObject]@{ Target = $folder; Account = $Account; Change = 'Added'; Detail = 'Modify' } }
        }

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

        It 'writes the sync settings with their defaults' {
            $null = Initialize-PSBarCentral -Endpoints $endpoints

            $config = Import-PowerShellDataFile -Path $configFile
            $config.SyncBatchSize | Should -Be 500
            $config.StaleSyncHours | Should -Be 26
        }

        It 'leaves an older configuration without the sync settings alone' {
            $null = Initialize-PSBarCentral -Endpoints $endpoints
            # The same file as written before SyncBatchSize and StaleSyncHours existed.
            $lines = Get-Content -Path $configFile | Where-Object { $_ -notmatch '^\s*(SyncBatchSize|StaleSyncHours)\s*=' }
            Set-Content -Path $configFile -Value $lines
            $before = Get-Content -Path $configFile -Raw

            $result = Initialize-PSBarCentral -Endpoints $endpoints

            $result.Configuration | Should -Be 'Unchanged'
            Get-Content -Path $configFile -Raw | Should -BeExactly $before
        }

        It 'writes ExportPath with its default' {
            $null = Initialize-PSBarCentral -Endpoints $endpoints

            (Import-PowerShellDataFile -Path $configFile).ExportPath | Should -Be '%ProgramData%\PSBar\export'
        }

        It 'stores the service account and gives it Modify on the data, log, export and runs folders' {
            $result = Initialize-PSBarCentral -Endpoints $endpoints -ServiceAccount 'BAR\svc-psbar'

            (Import-PowerShellDataFile -Path $configFile).ServiceAccount | Should -Be 'BAR\svc-psbar'
            $result.ServiceAccount | Should -Be 'BAR\svc-psbar'
            @($result.ServiceAccess).Count | Should -Be 4
            # The paths with %ProgramData% expanded, and no Remote Management Users on the central host.
            Should -Invoke -ModuleName PSBar -CommandName Grant-PSBarServiceAccess -Times 1 -Exactly -ParameterFilter {
                ($Account -eq 'BAR\svc-psbar') -and (-not $RemoteManagement) -and
                ((@($Path) -join '|') -eq (@('data', 'logs', 'export', 'runs' | ForEach-Object { Join-Path -Path $programData -ChildPath "PSBar\$_" }) -join '|'))
            }
        }

        It 'installs the module for all users only with -InstallModule' {
            $without = Initialize-PSBarCentral -Endpoints $endpoints
            $with    = Initialize-PSBarCentral -Endpoints $endpoints -InstallModule

            $without.ModuleInstall | Should -BeNullOrEmpty
            $with.ModuleInstall.Status | Should -Be 'Installed'
            Should -Invoke -ModuleName PSBar -CommandName Copy-PSBarModule -Times 1 -Exactly
        }

        It 'sets no rights without a service account' {
            $result = Initialize-PSBarCentral -Endpoints $endpoints

            $result.ServiceAccount | Should -BeNullOrEmpty
            Should -Invoke -ModuleName PSBar -CommandName Grant-PSBarServiceAccess -Times 0 -Exactly
        }

        It 'refuses a service account that is not DOMAIN\name' {
            { Initialize-PSBarCentral -Endpoints $endpoints -ServiceAccount 'svc-psbar' } | Should -Throw
            Test-Path -Path $configFile | Should -BeFalse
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

Describe 'Install-PSBar' {
    BeforeAll {
        $moduleVersion = (Import-PowerShellDataFile -Path (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1')).ModuleVersion
        # The example configuration is a valid central configuration with two
        # endpoints: PSBAR-CAFE (Cafetaria) and PSBAR-AFD1 (Afdelingsbar).
        Copy-Item -Path $examplePath -Destination 'TestDrive:\central.psd1'
    }

    BeforeEach {
        # Conditions, configuration and logging.
        Mock -ModuleName PSBar -CommandName Assert-PSBarHostRole -MockWith { }
        Mock -ModuleName PSBar -CommandName Assert-PSBarPermission -MockWith { }
        Mock -ModuleName PSBar -CommandName Resolve-PSBarConfigPath -MockWith { 'TestDrive:\central.psd1' }
        Mock -ModuleName PSBar -CommandName Write-PSBarLog -MockWith { }
        # No real wait before a second copy attempt.
        Mock -ModuleName PSBar -CommandName Start-Sleep -MockWith { }

        # Every host is ready and has no PSBar yet, unless a test says otherwise.
        Mock -ModuleName PSBar -CommandName Test-PSBarPrerequisite -MockWith {
            foreach ($computer in $ComputerName) {
                [PSCustomObject]@{ HostName = $computer; Ready = $true; PSVersion = '5.1.17763.1'; InstalledVersion = $null; Problems = @() }
            }
        }

        # Central database.
        Mock -ModuleName PSBar -CommandName Register-PSBarLocation -MockWith { [guid]'11111111-2222-3333-4444-555555555555' }
        Mock -ModuleName PSBar -CommandName Get-PSBarCatalog -MockWith {
            [PSCustomObject]@{ LocationId = [string]$LocationId; GeneratedUtc = '2026-12-01T10:00:00Z'; Location = @(); Suppliers = @(); Products = @() }
        }

        # Remoting: sessions are plain objects with a ComputerName.
        Mock -ModuleName PSBar -CommandName New-PSSession -MockWith {
            foreach ($computer in $ComputerName) { [PSCustomObject]@{ ComputerName = $computer } }
        }
        Mock -ModuleName PSBar -CommandName Remove-PSSession -RemoveParameterType 'Session' -MockWith { }
        # Copy-Item itself cannot be mocked with a fake session (its dynamic
        # parameters bind -ToSession to the real PSSession type), so the copy
        # goes through Copy-PSBarItemToSession, which is mocked here.
        Mock -ModuleName PSBar -CommandName Copy-PSBarItemToSession -RemoveParameterType 'Session' -MockWith { }

        # Invoke-Command: the three script blocks are told apart by their text.
        Mock -ModuleName PSBar -CommandName Invoke-Command -RemoveParameterType 'Session' -MockWith { }
        Mock -ModuleName PSBar -CommandName Invoke-Command -RemoveParameterType 'Session' -ParameterFilter {
            $ScriptBlock.ToString() -match 'SqliteInstalled'
        } -MockWith {
            [PSCustomObject]@{ Modules = 'C:\Program Files\WindowsPowerShell\Modules'; Staging = 'C:\ProgramData\PSBar\install'; SqliteInstalled = $false }
        }
        Mock -ModuleName PSBar -CommandName Invoke-Command -RemoveParameterType 'Session' -ParameterFilter {
            $ScriptBlock.ToString() -match 'Register-PSBarEventSource'
        } -MockWith {
            foreach ($item in $Session) {
                [PSCustomObject]@{ PSComputerName = $item.ComputerName; Success = $true; Step = ''; Error = ''; SchemaVersion = 2; Catalog = 'Product 37 new, 0 updated' }
            }
        }
    }

    Context 'conditions' {
        It 'stops without the Admin role and contacts no host' {
            Mock -ModuleName PSBar -CommandName Assert-PSBarPermission -MockWith { throw 'Access denied: this action needs the role Admin.' }

            { Install-PSBar } | Should -Throw -ExpectedMessage '*Admin*'
            Should -Invoke -ModuleName PSBar -CommandName Test-PSBarPrerequisite -Times 0 -Exactly
        }

        It 'reports a host that is not listed in Endpoints as Failed' {
            $result = Install-PSBar -ComputerName 'PSBAR-ONBEKEND'

            $result.Status | Should -Be 'Failed'
            $result.Message | Should -BeLike '*not listed in Endpoints*'
            Should -Invoke -ModuleName PSBar -CommandName Test-PSBarPrerequisite -Times 0 -Exactly
        }
    }

    Context 'a new installation' {
        It 'installs on every endpoint of the configuration' {
            $results = @(Install-PSBar)

            $results.Count | Should -Be 2
            $results[0].HostName | Should -Be 'PSBAR-CAFE'
            $results[1].HostName | Should -Be 'PSBAR-AFD1'
            foreach ($result in $results) {
                $result.PSObject.TypeNames | Should -Contain 'PSBar.InstallResult'
                $result.Status | Should -Be 'Installed'
                $result.Version | Should -Be $moduleVersion
                $result.PreviousVersion | Should -BeNullOrEmpty
                $result.DurationSeconds | Should -BeGreaterOrEqual 0
                $result.Message | Should -BeLike '*Schema version 2*'
            }
        }

        It 'registers the location of each host with its LocationName from Endpoints' {
            $null = Install-PSBar

            Should -Invoke -ModuleName PSBar -CommandName Register-PSBarLocation -Times 1 -Exactly -ParameterFilter {
                ($HostName -eq 'PSBAR-CAFE') -and ($LocationName -eq 'Cafetaria')
            }
            Should -Invoke -ModuleName PSBar -CommandName Register-PSBarLocation -Times 1 -Exactly -ParameterFilter {
                ($HostName -eq 'PSBAR-AFD1') -and ($LocationName -eq 'Afdelingsbar')
            }
        }

        It 'copies PSSQLite, PSBar and the catalog to each host' {
            $null = Install-PSBar

            Should -Invoke -ModuleName PSBar -CommandName Copy-PSBarItemToSession -Times 6 -Exactly
            Should -Invoke -ModuleName PSBar -CommandName Copy-PSBarItemToSession -Times 2 -Exactly -ParameterFilter {
                ($Destination -like '*\PSSQLite') -and (@($Path | Where-Object { $_ -like '*LICENSE' }).Count -eq 1)
            }
            Should -Invoke -ModuleName PSBar -CommandName Copy-PSBarItemToSession -Times 2 -Exactly -ParameterFilter {
                ($Destination -like '*\PSBar') -and (@($Path | Where-Object { $_ -like '*vendor' }).Count -eq 0)
            }
        }

        It 'does not copy PSSQLite when that version is installed already' {
            Mock -ModuleName PSBar -CommandName Invoke-Command -RemoveParameterType 'Session' -ParameterFilter {
                $ScriptBlock.ToString() -match 'SqliteInstalled'
            } -MockWith {
                [PSCustomObject]@{ Modules = 'C:\Program Files\WindowsPowerShell\Modules'; Staging = 'C:\ProgramData\PSBar\install'; SqliteInstalled = $true }
            }

            $null = Install-PSBar -ComputerName 'PSBAR-CAFE'

            Should -Invoke -ModuleName PSBar -CommandName Copy-PSBarItemToSession -Times 0 -Exactly -ParameterFilter { $Destination -like '*\PSSQLite' }
            Should -Invoke -ModuleName PSBar -CommandName Copy-PSBarItemToSession -Times 2 -Exactly
        }

        It 'sends a configuration with HostRole Endpoint and the LocationName and LocationId of the host' {
            $null = Install-PSBar -ComputerName 'PSBAR-CAFE'

            Should -Invoke -ModuleName PSBar -CommandName Invoke-Command -Times 1 -Exactly -ParameterFilter {
                ($ScriptBlock.ToString() -match 'psbarBackup') -and
                ($ArgumentList[5] -match "HostRole\s+=\s+'Endpoint'") -and
                ($ArgumentList[5] -match "LocationName\s+=\s+'Cafetaria'") -and
                ($ArgumentList[5] -match "LocationId\s+=\s+'11111111-2222-3333-4444-555555555555'") -and
                ($ArgumentList[5] -match 'Endpoints\s+=\s+@\(\)')
            }
        }

        It 'puts the ServiceAccount of the central configuration in the configuration of the endpoint' {
            $null = Install-PSBar -ComputerName 'PSBAR-CAFE'

            Should -Invoke -ModuleName PSBar -CommandName Invoke-Command -Times 1 -Exactly -ParameterFilter {
                ($ScriptBlock.ToString() -match 'psbarBackup') -and ($ArgumentList[5] -match "ServiceAccount\s+=\s+'BAR\\svc-psbar'")
            }
        }

        It 'gives the service account its rights in the setup on the host, with Remote Management Users' {
            $null = Install-PSBar -ComputerName 'PSBAR-CAFE'

            Should -Invoke -ModuleName PSBar -CommandName Invoke-Command -Times 1 -Exactly -ParameterFilter {
                $ScriptBlock.ToString() -match 'Grant-PSBarServiceAccess -Account \$account -Path \$paths -RemoteManagement'
            }
        }

        It 'gives the role groups Modify on the data and log folders in the setup on the host' {
            $null = Install-PSBar -ComputerName 'PSBAR-CAFE'

            Should -Invoke -ModuleName PSBar -CommandName Invoke-Command -Times 1 -Exactly -ParameterFilter {
                $ScriptBlock.ToString() -match 'Grant-PSBarRoleAccess -Path \$paths'
            }
        }

        It 'registers the Maintenance task in the setup on the host' {
            $null = Install-PSBar -ComputerName 'PSBAR-CAFE'

            Should -Invoke -ModuleName PSBar -CommandName Invoke-Command -Times 1 -Exactly -ParameterFilter {
                $ScriptBlock.ToString() -match 'Register-PSBarTask -Type Maintenance -Confirm:\$false'
            }
        }

        It 'reports the rights of the service account in the message' {
            Mock -ModuleName PSBar -CommandName Invoke-Command -RemoveParameterType 'Session' -ParameterFilter {
                $ScriptBlock.ToString() -match 'Register-PSBarEventSource'
            } -MockWith {
                foreach ($item in $Session) {
                    [PSCustomObject]@{
                        PSComputerName = $item.ComputerName; Success = $true; Step = ''; Error = ''; SchemaVersion = 4; Catalog = 'Product 37 new, 0 updated'
                        ServiceAccess = 'Service account BAR\svc-psbar: 3 right(s) added, 0 already in place.'
                        Task = 'Maintenance task created, daily at 03:30.'
                    }
                }
            }

            $result = Install-PSBar -ComputerName 'PSBAR-CAFE'

            $result.Status | Should -Be 'Installed'
            $result.Message | Should -BeLike '*Service account BAR\svc-psbar: 3 right(s) added*Maintenance task created, daily at 03:30.'
        }

        It 'runs the setup on all hosts in one parallel call with the ThrottleLimit of the configuration' {
            $null = Install-PSBar

            Should -Invoke -ModuleName PSBar -CommandName Invoke-Command -Times 1 -Exactly -ParameterFilter {
                ($ScriptBlock.ToString() -match 'Register-PSBarEventSource') -and (@($Session).Count -eq 2) -and ($ThrottleLimit -eq 5)
            }
            Should -Invoke -ModuleName PSBar -CommandName New-PSSession -Times 1 -Exactly -ParameterFilter { $ThrottleLimit -eq 5 }
        }

        It 'closes every session' {
            $null = Install-PSBar

            Should -Invoke -ModuleName PSBar -CommandName Remove-PSSession -Times 2 -Exactly
        }
    }

    Context 'versions' {
        It 'leaves a host with the same version alone' {
            Mock -ModuleName PSBar -CommandName Test-PSBarPrerequisite -MockWith {
                # The body of a mock runs in the scope of the test: $moduleVersion
                # from BeforeAll is visible here, $script: of the module is not.
                [PSCustomObject]@{ HostName = 'PSBAR-CAFE'; Ready = $true; PSVersion = '5.1.17763.1'; InstalledVersion = $moduleVersion; Problems = @() }
            }

            $result = Install-PSBar -ComputerName 'PSBAR-CAFE'

            $result.Status | Should -Be 'UpToDate'
            Should -Invoke -ModuleName PSBar -CommandName New-PSSession -Times 0 -Exactly
            Should -Invoke -ModuleName PSBar -CommandName Copy-PSBarItemToSession -Times 0 -Exactly
            Should -Invoke -ModuleName PSBar -CommandName Register-PSBarLocation -Times 0 -Exactly
        }

        It 'installs the same version again with -Force' {
            Mock -ModuleName PSBar -CommandName Test-PSBarPrerequisite -MockWith {
                # The body of a mock runs in the scope of the test: $moduleVersion
                # from BeforeAll is visible here, $script: of the module is not.
                [PSCustomObject]@{ HostName = 'PSBAR-CAFE'; Ready = $true; PSVersion = '5.1.17763.1'; InstalledVersion = $moduleVersion; Problems = @() }
            }

            $result = Install-PSBar -ComputerName 'PSBAR-CAFE' -Force

            $result.Status | Should -Be 'Installed'
            $result.Message | Should -BeLike 'Reinstalled*'
            Should -Invoke -ModuleName PSBar -CommandName Copy-PSBarItemToSession -Times 2 -Exactly -ParameterFilter { $Destination -like '*\PSBar' -or $Destination -like '*\PSSQLite' }
        }

        It 'upgrades an older version and says that it stays available' {
            Mock -ModuleName PSBar -CommandName Test-PSBarPrerequisite -MockWith {
                [PSCustomObject]@{ HostName = 'PSBAR-CAFE'; Ready = $true; PSVersion = '5.1.17763.1'; InstalledVersion = '0.0.1'; Problems = @() }
            }

            $result = Install-PSBar -ComputerName 'PSBAR-CAFE'

            $result.Status | Should -Be 'Upgraded'
            $result.PreviousVersion | Should -Be '0.0.1'
            $result.Message | Should -BeLike '*0.0.1 stays available*'
        }

        It 'does not replace a newer version without -Force' {
            Mock -ModuleName PSBar -CommandName Test-PSBarPrerequisite -MockWith {
                [PSCustomObject]@{ HostName = 'PSBAR-CAFE'; Ready = $true; PSVersion = '5.1.17763.1'; InstalledVersion = '99.0.0'; Problems = @() }
            }

            $result = Install-PSBar -ComputerName 'PSBAR-CAFE'

            $result.Status | Should -Be 'Failed'
            $result.Message | Should -BeLike '*newer*-Force*'
            Should -Invoke -ModuleName PSBar -CommandName New-PSSession -Times 0 -Exactly
        }
    }

    Context 'a host that fails does not stop the others' {
        It 'reports a host that is not ready and installs the other' {
            Mock -ModuleName PSBar -CommandName Test-PSBarPrerequisite -MockWith {
                [PSCustomObject]@{ HostName = 'PSBAR-CAFE'; Ready = $true; PSVersion = '5.1.17763.1'; InstalledVersion = $null; Problems = @() }
                [PSCustomObject]@{ HostName = 'PSBAR-AFD1'; Ready = $false; PSVersion = $null; InstalledVersion = $null; Problems = @("DNS: 'PSBAR-AFD1' cannot be resolved.") }
            }

            $results = @(Install-PSBar)

            $results[0].Status | Should -Be 'Installed'
            $results[1].Status | Should -Be 'NotReady'
            $results[1].Message | Should -BeLike 'DNS:*'
            Should -Invoke -ModuleName PSBar -CommandName New-PSSession -Times 1 -Exactly -ParameterFilter { @($ComputerName) -notcontains 'PSBAR-AFD1' }
        }

        It 'reports a host whose session cannot be opened' {
            Mock -ModuleName PSBar -CommandName New-PSSession -MockWith {
                [PSCustomObject]@{ ComputerName = 'PSBAR-CAFE' }
                # -ErrorAction Continue: as a real New-PSSession, a non-terminating error.
                Write-Error -Message '[PSBAR-AFD1] Connecting to remote server PSBAR-AFD1 failed: Access is denied.' -TargetObject 'PSBAR-AFD1' -ErrorAction Continue
            }

            $results = @(Install-PSBar)

            $results[0].Status | Should -Be 'Installed'
            $results[1].Status | Should -Be 'Failed'
            $results[1].Message | Should -BeLike 'Could not open a session*'
        }

        It 'reports a host where the copy fails, installs the other and closes both sessions' {
            Mock -ModuleName PSBar -CommandName Copy-PSBarItemToSession -RemoveParameterType 'Session' -ParameterFilter {
                $Session.ComputerName -eq 'PSBAR-AFD1'
            } -MockWith {
                throw 'There is not enough space on the disk.'
            }

            $results = @(Install-PSBar)

            $results[0].Status | Should -Be 'Installed'
            $results[1].Status | Should -Be 'Failed'
            $results[1].Message | Should -BeLike 'Copying to PSBAR-AFD1 failed after 2 attempts*not enough space*'
            Should -Invoke -ModuleName PSBar -CommandName Remove-PSSession -Times 2 -Exactly
        }

        It 'tries the copy again once when it breaks off, and then installs' {
            # A hashtable, so the mock can count down: its body runs in the
            # scope of the test and changes the same object.
            $copyFailures = @{ Left = 1 }
            Mock -ModuleName PSBar -CommandName Copy-PSBarItemToSession -RemoveParameterType 'Session' -ParameterFilter {
                $Session.ComputerName -eq 'PSBAR-CAFE'
            } -MockWith {
                if ($copyFailures.Left -gt 0) {
                    $copyFailures.Left = $copyFailures.Left - 1
                    throw 'Starting a command on the remote server failed.'
                }
            }

            $results = @(Install-PSBar)

            $results[0].Status | Should -Be 'Installed'
            $results[1].Status | Should -Be 'Installed'
            Should -Invoke -ModuleName PSBar -CommandName Start-Sleep -Times 1 -Exactly
            Should -Invoke -ModuleName PSBar -CommandName Write-PSBarLog -Times 1 -Exactly -ParameterFilter {
                ($Level -eq 'Warning') -and ($Message -like '*PSBAR-CAFE*copy attempt 1 failed*')
            }
            # The session was not broken, so it is used again: no new session.
            Should -Invoke -ModuleName PSBar -CommandName New-PSSession -Times 1 -Exactly
        }

        It 'opens a new session before the second attempt when the first one broke' {
            Mock -ModuleName PSBar -CommandName New-PSSession -MockWith {
                foreach ($computer in $ComputerName) { [PSCustomObject]@{ ComputerName = $computer; State = 'Broken' } }
            }
            $copyFailures = @{ Left = 1 }
            Mock -ModuleName PSBar -CommandName Copy-PSBarItemToSession -RemoveParameterType 'Session' -ParameterFilter {
                $Session.ComputerName -eq 'PSBAR-CAFE'
            } -MockWith {
                if ($copyFailures.Left -gt 0) {
                    $copyFailures.Left = $copyFailures.Left - 1
                    throw 'Starting a command on the remote server failed.'
                }
            }

            $results = @(Install-PSBar)

            $results[0].Status | Should -Be 'Installed'
            $results[1].Status | Should -Be 'Installed'
            Should -Invoke -ModuleName PSBar -CommandName New-PSSession -Times 1 -Exactly -ParameterFilter {
                (@($ComputerName).Count -eq 1) -and (@($ComputerName)[0] -eq 'PSBAR-CAFE')
            }
            # The broken session, and at the end the two sessions in use.
            Should -Invoke -ModuleName PSBar -CommandName Remove-PSSession -Times 3 -Exactly
        }

        It 'reports the step that failed on the host' {
            Mock -ModuleName PSBar -CommandName Invoke-Command -RemoveParameterType 'Session' -ParameterFilter {
                $ScriptBlock.ToString() -match 'Register-PSBarEventSource'
            } -MockWith {
                [PSCustomObject]@{ PSComputerName = 'PSBAR-CAFE'; Success = $false; Step = 'Initialize-PSBarDatabase'; Error = 'Disk full.'; SchemaVersion = $null; Catalog = '' }
                [PSCustomObject]@{ PSComputerName = 'PSBAR-AFD1'; Success = $true; Step = ''; Error = ''; SchemaVersion = 2; Catalog = '' }
            }

            $results = @(Install-PSBar)

            $results[0].Status | Should -Be 'Failed'
            $results[0].Message | Should -BeLike "*step 'Initialize-PSBarDatabase'*Disk full*"
            $results[1].Status | Should -Be 'Installed'
        }
    }

    Context 'WhatIf' {
        It 'checks the hosts but changes nothing and returns nothing for them' {
            $results = @(Install-PSBar -WhatIf)

            $results.Count | Should -Be 0
            Should -Invoke -ModuleName PSBar -CommandName Test-PSBarPrerequisite -Times 1 -Exactly
            Should -Invoke -ModuleName PSBar -CommandName Register-PSBarLocation -Times 0 -Exactly
            Should -Invoke -ModuleName PSBar -CommandName New-PSSession -Times 0 -Exactly
            Should -Invoke -ModuleName PSBar -CommandName Copy-PSBarItemToSession -Times 0 -Exactly
            Should -Invoke -ModuleName PSBar -CommandName Invoke-Command -Times 0 -Exactly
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
