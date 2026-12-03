# Lab tests: run against the real lab, on PSBAR-CENTRAL, as an account with the
# Admin role (for example BAR\Administrator, member of PSBar-Admins). They
# change the lab: Install-PSBar installs or upgrades PSBar on the endpoints.
#
#   Invoke-Pester -Path C:\PSBar\Tests\Lab -TagFilter Lab -Output Detailed
#
# Tagged 'Lab': Invoke-PSBarTests.ps1 (and so the CI) skips them by default.
# All code is inside BeforeAll and It, never at the top of the file: Pester
# runs the top of every file during discovery, also when the tag is skipped,
# and in the CI there is no lab and no configuration.

Describe 'Deployment in the lab' -Tag 'Lab' {
    BeforeAll {
        $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
        Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

        $config = Get-PSBarConfig -Force
        if ($config.HostRole -ne 'Central') {
            throw "The lab tests run on the central host; this computer has HostRole '$($config.HostRole)'."
        }
        $endpointNames = @($config.Endpoints | ForEach-Object { $_.HostName })
        $version = (Import-PowerShellDataFile -Path (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1')).ModuleVersion
    }

    It 'has two bar locations in the configuration' {
        $endpointNames.Count | Should -Be 2
    }

    It 'installs PSBar on both bar locations (Installed, Upgraded or UpToDate)' {
        $results = @(Install-PSBar -Confirm:$false)

        $results.Count | Should -Be $endpointNames.Count
        foreach ($result in $results) {
            $result.Status | Should -BeIn @('Installed', 'Upgraded', 'UpToDate') -Because "$($result.HostName): $($result.Message)"
            $result.Version | Should -Be $version
        }
    }

    It 'reports UpToDate for both bar locations on a second run' {
        $results = @(Install-PSBar -Confirm:$false)

        $results.Count | Should -Be $endpointNames.Count
        foreach ($result in $results) {
            $result.Status | Should -Be 'UpToDate' -Because "$($result.HostName): $($result.Message)"
        }
    }

    It 'reports no deployment issues for both bar locations with Test-PSBarEndpoint' {
        $results = @(Test-PSBarEndpoint)

        $results.Count | Should -Be $endpointNames.Count
        foreach ($result in $results) {
            $result.Reachable | Should -BeTrue -Because $result.HostName
            # The sync status is tested in Sync.Lab.Tests.ps1, the scheduled
            # tasks in Scheduling.Lab.Tests.ps1: right after a fresh install a
            # location was never synchronized and has no backup yet. Those are
            # 'Sync:' and 'Backup:' issues, not deployment problems.
            $other = @($result.Issues | Where-Object { ($_ -notlike 'Sync:*') -and ($_ -notlike 'Backup:*') })
            $other.Count | Should -Be 0 -Because "$($result.HostName): $($other -join ' ')"
        }
    }

    It 'has the catalog of its location in the database of each bar location' {
        foreach ($hostName in $endpointNames) {
            # On the endpoint: its LocationId and what its database holds. The
            # database functions are private, so they run inside the module.
            $remote = Invoke-Command -ComputerName $hostName -ErrorAction Stop -ScriptBlock {
                $module = Import-Module -Name PSBar -Force -PassThru -ErrorAction Stop
                $endpointConfig = Get-PSBarConfig -Force
                & $module {
                    param ($locationId)
                    New-Object -TypeName PSObject -Property @{
                        HostRole    = (Get-PSBarConfig).HostRole
                        LocationId  = $locationId
                        Locations   = [int](Invoke-PSBarQuery -Query 'SELECT COUNT(*) FROM Location WHERE Id = @Id;' -SqlParameters @{ Id = $locationId } -As Scalar)
                        SupplierIds = @(Invoke-PSBarQuery -Query 'SELECT Id FROM Supplier;' -As Rows | ForEach-Object { [string]$_.Id })
                        ProductIds  = @(Invoke-PSBarQuery -Query 'SELECT Id FROM Product;' -As Rows | ForEach-Object { [string]$_.Id })
                    }
                } $endpointConfig.LocationId
            }

            # On the central host: the catalog that was sent to this location.
            $catalog = Get-PSBarCatalog -LocationId $remote.LocationId

            $remote.HostRole | Should -Be 'Endpoint' -Because $hostName
            $remote.Locations | Should -Be 1 -Because "$hostName must have its own Location row"
            @($catalog.Products).Count | Should -BeGreaterThan 0 -Because 'the central catalog must have products (load the demo catalog with Initialize-PSBarCentral)'
            # Every product and supplier of the catalog must be there. Not "the
            # same number": a product removed centrally later stays on an endpoint.
            $missingProducts  = @($catalog.Products | Where-Object { @($remote.ProductIds) -notcontains [string]$_.Id })
            $missingSuppliers = @($catalog.Suppliers | Where-Object { @($remote.SupplierIds) -notcontains [string]$_.Id })
            $missingProducts.Count | Should -Be 0 -Because "$hostName misses product(s): $(($missingProducts | ForEach-Object { $_.Name }) -join ', ')"
            $missingSuppliers.Count | Should -Be 0 -Because "$hostName misses supplier(s): $(($missingSuppliers | ForEach-Object { $_.Name }) -join ', ')"
        }
    }
}
