BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force
}

Describe 'Catalog from the central host to an endpoint' -Tag 'Integration' {
    BeforeAll {
        $centralData  = Join-Path -Path $TestDrive -ChildPath 'central'
        $endpointData = Join-Path -Path $TestDrive -ChildPath 'endpoint'
        $logPath      = Join-Path -Path $TestDrive -ChildPath 'logs'
        $locationId   = [guid]::NewGuid().ToString()

        # The test user is a Manager; the real event log is never used.
        Mock -ModuleName PSBar -CommandName Get-PSBarIdentityGroup -MockWith { 'BAR\PSBar-Managers' }
        Mock -ModuleName PSBar -CommandName Write-PSBarEventLogEntry -MockWith { }

        # Switches this test session between "central host" and "endpoint" by
        # putting a configuration in the module's configuration cache. Each
        # host has its own database folder.
        function Set-TestHost {
            param ([ValidateSet('Central', 'Endpoint')][string]$Role)

            if ($Role -eq 'Central') {
                $settings = @{ HostRole = 'Central'; LocationName = ''; LocationId = ''; DataPath = $centralData }
            }
            else {
                $settings = @{ HostRole = 'Endpoint'; LocationName = 'Cafetaria'; LocationId = $locationId; DataPath = $endpointData }
            }
            $settings.LogPath = $logPath

            InModuleScope PSBar -Parameters $settings {
                $script:PSBarConfig = @{
                    HostRole                  = $HostRole
                    LocationName              = $LocationName
                    LocationId                = $LocationId
                    DataPath                  = $DataPath
                    LogPath                   = $LogPath
                    LogLevel                  = 'Error'
                    EventLogSource            = 'PSBar'
                    ThrottleLimit             = 5
                    ClockSkewThresholdSeconds = 120
                    Categories                = @('Bier', 'Wijn', 'Frisdrank', 'Water', 'Chips', 'Chocolade')
                    Endpoints                 = @()
                    Roles                     = @{
                        Teller  = @('BAR\PSBar-Tellers')
                        Manager = @('BAR\PSBar-Managers')
                        Admin   = @('BAR\PSBar-Admins')
                    }
                    Mail                      = @{ SmtpServer = 'smtp.bar.lab'; Port = 25; From = 'psbar@bar.lab' }
                }
            }
        }

        function Get-ImportCount {
            param ($Result, [string]$Type, [string]$Kind)
            ($Result | Where-Object { $_.Type -eq $Type }).$Kind
        }

        # --- Central host: database, location, supplier, two products ---
        Set-TestHost -Role Central
        $null = Initialize-PSBarDatabase -Path (Join-Path -Path $centralData -ChildPath 'psbar.db')
        InModuleScope PSBar -Parameters @{ LocationId = $locationId } {
            $null = Invoke-PSBarQuery -As NonQuery `
                -Query 'INSERT INTO Location (Id, Name, HostName, Active) VALUES (@Id, @Name, @HostName, 1);' `
                -SqlParameters @{ Id = $LocationId; Name = 'Cafetaria'; HostName = 'PSBAR-CAFE' }
        }
        $null = New-PSBarSupplier -Name 'Brouwerij Het Anker' -Email 'orders@hetanker.be' -LeadTimeDays 2 -ReviewDays 7
        $leffe = New-PSBarProduct -Name 'Leffe Blond 33cl' -Category 'bier' -Supplier 'Brouwerij Het Anker' -PackSize 24 -MinStock 48
        $null  = New-PSBarProduct -Name 'Spa Blauw 50cl' -Category 'Water' -PackSize 24 -MinStock 24
        $firstCatalog = Get-PSBarCatalog -LocationId $locationId

        # --- Endpoint: empty database ---
        Set-TestHost -Role Endpoint
        $null = Initialize-PSBarDatabase -Path (Join-Path -Path $endpointData -ChildPath 'psbar.db')
    }

    AfterAll {
        # Release SQLite file handles before Pester deletes TestDrive (see Database.Tests.ps1).
        [GC]::Collect()
        [GC]::WaitForPendingFinalizers()
        [GC]::Collect()
    }

    It 'builds a catalog with the location, the supplier and the products' {
        $firstCatalog.LocationId | Should -Be $locationId
        @($firstCatalog.Location).Count | Should -Be 1
        @($firstCatalog.Suppliers).Count | Should -Be 1
        @($firstCatalog.Products).Count | Should -Be 2
        # The category is stored with the spelling from the configuration.
        ($firstCatalog.Products | Where-Object { $_.Id -eq $leffe.Id }).Category | Should -BeExactly 'Bier'
    }

    It 'imports the catalog into an empty database' {
        Set-TestHost -Role Endpoint
        $result = @(Import-PSBarCatalog -Catalog $firstCatalog)

        Get-ImportCount -Result $result -Type Location -Kind Inserted | Should -Be 1
        Get-ImportCount -Result $result -Type Supplier -Kind Inserted | Should -Be 1
        Get-ImportCount -Result $result -Type Product  -Kind Inserted | Should -Be 2
        foreach ($type in 'Location', 'Supplier', 'Product') {
            Get-ImportCount -Result $result -Type $type -Kind Updated | Should -Be 0
        }

        @(Get-PSBarProduct).Count | Should -Be 2
        (Get-PSBarSupplier).Name | Should -Be 'Brouwerij Het Anker'
    }

    It 'changes nothing when the same catalog is imported again' {
        Set-TestHost -Role Endpoint
        $result = @(Import-PSBarCatalog -Catalog $firstCatalog)

        foreach ($type in 'Location', 'Supplier', 'Product') {
            Get-ImportCount -Result $result -Type $type -Kind Inserted | Should -Be 0
            Get-ImportCount -Result $result -Type $type -Kind Updated  | Should -Be 0
        }
        Get-ImportCount -Result $result -Type Product -Kind Unchanged | Should -Be 2
    }

    It 'updates a product whose name changed on the central host' {
        Set-TestHost -Role Central
        Set-PSBarProduct -Id $leffe.Id -Name 'Leffe Blond 33 cl'
        $renamedCatalog = Get-PSBarCatalog -LocationId $locationId

        Set-TestHost -Role Endpoint
        $result = @(Import-PSBarCatalog -Catalog $renamedCatalog)

        Get-ImportCount -Result $result -Type Product -Kind Updated   | Should -Be 1
        Get-ImportCount -Result $result -Type Product -Kind Unchanged | Should -Be 1
        (Get-PSBarProduct -Id $leffe.Id).Name | Should -Be 'Leffe Blond 33 cl'
    }

    It 'updates a product that already has stock counts, without error' {
        # A stock count on the endpoint that refers to the product.
        Set-TestHost -Role Endpoint
        InModuleScope PSBar -Parameters @{ LocationId = $locationId; ProductId = $leffe.Id } {
            $countId = [guid]::NewGuid().ToString()
            $null = Invoke-PSBarQuery -As NonQuery `
                -Query 'INSERT INTO StockCount (Id, LocationId, CountedUtc, CountedBy) VALUES (@Id, @LocationId, @CountedUtc, @CountedBy);' `
                -SqlParameters @{ Id = $countId; LocationId = $LocationId; CountedUtc = '2026-11-28T09:00:00Z'; CountedBy = 'BAR\test.teller' }
            $null = Invoke-PSBarQuery -As NonQuery `
                -Query 'INSERT INTO StockCountLine (CountId, ProductId, Quantity) VALUES (@CountId, @ProductId, @Quantity);' `
                -SqlParameters @{ CountId = $countId; ProductId = $ProductId; Quantity = 30 }
        }

        Set-TestHost -Role Central
        Set-PSBarProduct -Id $leffe.Id -MinStock 72
        $changedCatalog = Get-PSBarCatalog -LocationId $locationId

        Set-TestHost -Role Endpoint
        { $script:countedResult = @(Import-PSBarCatalog -Catalog $changedCatalog) } | Should -Not -Throw
        Get-ImportCount -Result $script:countedResult -Type Product -Kind Updated | Should -Be 1
        (Get-PSBarProduct -Id $leffe.Id).MinStock | Should -Be 72

        # The stock count line still exists and still points to the product.
        InModuleScope PSBar -Parameters @{ ProductId = $leffe.Id } {
            Invoke-PSBarQuery -As Scalar -Query 'SELECT COUNT(*) FROM StockCountLine WHERE ProductId = @Id;' -SqlParameters @{ Id = $ProductId } |
                Should -Be 1
        }
    }
}
