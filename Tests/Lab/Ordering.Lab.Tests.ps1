# Lab tests: run against the real lab, on PSBAR-CENTRAL, as an account with the
# Admin role (for example BAR\Administrator, member of PSBar-Admins), after
# Deployment.Lab.Tests.ps1 (PSBar must be installed on the endpoints).
#
#   Invoke-Pester -Path C:\PSBar\Tests\Lab -TagFilter Lab -Output Detailed
#
# They change the lab: when the central host has no demo history yet, they run
# lab\New-PSBarDemoHistory.ps1 -Force, which writes four weeks of invented
# counts and deliveries on every bar location, and then Sync-PSBarData. The
# history stays: a second run sees it and only synchronizes again.
#
# Tagged 'Lab': Invoke-PSBarTests.ps1 (and so the CI) skips them by default.
# All code is inside BeforeAll and It, never at the top of the file: Pester
# runs the top of every file during discovery, also when the tag is skipped,
# and in the CI there is no lab and no configuration.

Describe 'Ordering in the lab' -Tag 'Lab' {
    BeforeAll {
        $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
        $modulePath = Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1'
        Import-Module -Name $modulePath -Force

        $config = Get-PSBarConfig -Force
        if ($config.HostRole -ne 'Central') {
            throw "The lab tests run on the central host; this computer has HostRole '$($config.HostRole)'."
        }
        $locationNames = @($config.Endpoints | ForEach-Object { [string]$_.LocationName })

        # Demo history is there when every location has counts older than a
        # week in the central database (the other lab tests only add counts of today).
        $weekAgo = [DateTime]::UtcNow.AddDays(-7).ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture)
        $oldCounts = InModuleScope PSBar -Parameters @{ Before = $weekAgo } {
            @(Invoke-PSBarQuery -ErrorAction Stop -SqlParameters @{ Before = $Before } -Query @'
SELECT l.Name AS Location, COUNT(c.Id) AS Counts
  FROM Location l
  LEFT JOIN StockCount c ON c.LocationId = l.Id AND c.CountedUtc < @Before
 GROUP BY l.Name;
'@)
        }
        $missing = @($locationNames | Where-Object {
                $name = $_
                $row = $oldCounts | Where-Object { $_.Location -eq $name } | Select-Object -First 1
                ($null -eq $row) -or ([int]$row.Counts -lt 7)
            })

        $history = @()
        if ($missing.Count -gt 0) {
            $history = @(& (Join-Path -Path $repoRoot -ChildPath 'lab\New-PSBarDemoHistory.ps1') -Force -Confirm:$false)
            # The demo script imports the module again; import it once more for this file.
            Import-Module -Name $modulePath -Force
        }
        $syncResults = @(Sync-PSBarData -Confirm:$false)
        $products = @(Get-PSBarProduct | Where-Object { $_.Active })
    }

    AfterAll {
        # The Send test changes the configuration in memory only; read the file again.
        $null = Get-PSBarConfig -Force
    }

    It 'has written the demo history when it was missing, and synchronized every location' {
        foreach ($result in $history) {
            $result.Status | Should -Be 'Created' -Because "$($result.HostName): $($result.Message)"
            $result.Counts | Should -BeGreaterOrEqual 28
        }
        foreach ($result in $syncResults) {
            $result.Status | Should -BeIn @('Synced', 'NothingToSync') -Because "$($result.HostName): $($result.Message)"
        }
    }

    It 'gives an AvgPerDay for every active product at every location' {
        $consumption = @(Get-PSBarConsumption -Days 28)

        foreach ($location in $locationNames) {
            foreach ($product in $products) {
                $row = $consumption | Where-Object { ($_.Location -eq $location) -and ($_.Product -eq $product.Name) } | Select-Object -First 1
                $row | Should -Not -BeNullOrEmpty -Because "$($product.Name) at $location needs consumption intervals"
                $row.AvgPerDay | Should -Not -BeNullOrEmpty -Because "$($product.Name) at $location needs a valid interval"
            }
        }
    }

    It 'detects the deliberate anomaly' {
        $anomalies = @(Get-PSBarConsumption -Days 28 -Detailed | Where-Object { $_.IsAnomaly })

        $anomalies.Count | Should -BeGreaterThan 0
        # When the history was written in this run, the known anomaly must be among them.
        foreach ($result in @($history | Where-Object { $null -ne $_.AnomalyProduct })) {
            $match = @($anomalies | Where-Object {
                    ($_.Location -eq $result.Location) -and ($_.Product -eq $result.AnomalyProduct) -and
                    ($_.FromUtc -lt $result.AnomalyUtc) -and ($_.ToUtc -ge $result.AnomalyUtc)
                })
            $match.Count | Should -Be 1 -Because "the delivery of $($result.AnomalyProduct) on $($result.AnomalyUtc) at $($result.Location) was not registered"
        }
    }

    It 'gives order lines per supplier with Get-PSBarOrderProposal' {
        $lines = @(Get-PSBarOrderProposal -IncludeZero -WarningAction SilentlyContinue)
        $expectedSuppliers = @($products | ForEach-Object { $_.Supplier } | Where-Object { $_ } | Sort-Object -Unique)

        $lines.Count | Should -BeGreaterThan 0
        @($lines | ForEach-Object { $_.Supplier } | Sort-Object -Unique) -join ',' | Should -Be ($expectedSuppliers -join ',')
        foreach ($line in $lines) {
            $line.Reason | Should -BeIn @('Consumption', 'BelowMinimum', 'Sufficient', 'NoHistory')
            ($line.OrderQuantity % $line.PackSize) | Should -Be 0 -Because "$($line.Product) is ordered in whole packs"
        }
    }

    It 'writes an .eml file with Send-PSBarOrderProposal and PickupDirectory' {
        # Only in memory: the configuration file is not changed.
        $pickup = Join-Path -Path $TestDrive -ChildPath 'mail'
        InModuleScope PSBar -Parameters @{ Pickup = $pickup } {
            $changed = Get-PSBarConfig
            $changed.Mail = @{ DeliveryMethod = 'PickupDirectory'; PickupDirectory = $Pickup; From = 'psbar@bar.lab'; To = 'bestellingen@bar.lab' }
            $script:PSBarConfig = $changed
        }

        $results = @(Get-PSBarOrderProposal -IncludeZero -WarningAction SilentlyContinue | Send-PSBarOrderProposal -WarningAction SilentlyContinue)

        $results.Count | Should -Be 1
        $results[0].DeliveryMethod | Should -Be 'PickupDirectory'
        $files = @(Get-ChildItem -Path $pickup -Filter '*.eml')
        $files.Count | Should -Be 1
        $results[0].Path | Should -Be $files[0].FullName
        $text = Get-Content -Path $files[0].FullName -Raw
        $text | Should -Match '(?m)^Subject: PSBar order proposal '
        $text | Should -Match '(?m)^To: bestellingen@bar\.lab'
        $text | Should -Match 'bestelvoorstel_'
    }
}
