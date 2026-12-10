# Lab tests: run against the real lab, on PSBAR-CENTRAL, as an account with the
# Admin role (for example BAR\Administrator, member of PSBar-Admins), after
# Deployment.Lab.Tests.ps1 (PSBar 1.1.0 and schema 6 on every host).
#
#   Invoke-Pester -Path C:\PSBar\Tests\Lab\Activities.Lab.Tests.ps1 -TagFilter Lab -Output Detailed
#
# In a remote session (Enter-PSSession), start a new powershell.exe for the
# tests: Pester with mocks needs more nested calls than a remote session allows
# (ScriptCallDepthException). See docs\probleemoplossing.md.
#
# They change the lab: lab\New-PSBarDemoHistory.ps1 -Continue adds the days
# since the newest count of every location, with two parties and a family day
# in the last week when every location simulates those days, and creates those
# activities on the central host. Then
# Sync-PSBarData and Update-PSBarActivityFactor learn the factors. A future
# party is added for one test and removed again afterwards.
#
# Tagged 'Lab': Invoke-PSBarTests.ps1 (and so the CI) skips them by default.
# All code is inside BeforeAll and It, never at the top of the file: Pester
# runs the top of every file during discovery, also when the tag is skipped.

Describe 'Activities in the lab' -Tag 'Lab' {
    BeforeAll {
        $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
        $modulePath = Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1'
        Import-Module -Name $modulePath -Force

        $config = Get-PSBarConfig -Force
        if ($config.HostRole -ne 'Central') {
            throw "The lab tests run on the central host; this computer has HostRole '$($config.HostRole)'."
        }

        # 1. Demo history with activities, from the newest count of every location.
        $history = @(& (Join-Path -Path $repoRoot -ChildPath 'lab\New-PSBarDemoHistory.ps1') -Continue -Confirm:$false)
        # The demo script imports the module again; import it once more for this file.
        Import-Module -Name $modulePath -Force

        # 2. Bring it to the central host and learn from it.
        $syncResults = @(Sync-PSBarData -Confirm:$false)
        $updates     = @(Update-PSBarActivityFactor -Confirm:$false)

        $feestFactor = InModuleScope PSBar {
            Invoke-PSBarQuery -As Scalar -Query @'
SELECT f.Factor
  FROM ActivityFactor f
  JOIN ActivityType t ON t.Id = f.ActivityTypeId
 WHERE t.Name = 'Feest' AND f.Category = 'Bier';
'@
        }
        $script:labParty = $null
    }

    AfterAll {
        # The future party of the last test is only for the test.
        if ($null -ne $script:labParty) {
            Remove-PSBarActivity -Id $script:labParty.Id -Confirm:$false -ErrorAction SilentlyContinue
        }
    }

    It 'has the demo activities in the past, and synchronized every location' {
        foreach ($result in $history) {
            $result.Status | Should -BeIn @('Created', 'Skipped') -Because "$($result.HostName): $($result.Message)"
        }
        foreach ($result in $syncResults) {
            $result.Status | Should -BeIn @('Synced', 'NothingToSync') -Because "$($result.HostName): $($result.Message)"
        }
        $demo = @(Get-PSBarActivity -To (Get-Date) | Where-Object { $_.Name -like '*(demo)' })
        $demo.Count | Should -BeGreaterOrEqual 3
        @($demo | Where-Object { $_.Type -eq 'Feest' }).Count | Should -BeGreaterOrEqual 2
    }

    It 'has learned a factor greater than 1.5 for Feest and Bier' {
        $feestFactor | Should -Not -BeNullOrEmpty -Because ('Update-PSBarActivityFactor must have measured the parties; its result: ' +
            (($updates | ForEach-Object { "$($_.Activity)/$($_.Category): $($_.Status)" }) -join '; '))
        [double]$feestFactor | Should -BeGreaterThan 1.5
    }

    It 'raises the order proposal with a future party' {
        $before = @(Get-PSBarOrderProposal -IncludeZero -WarningAction SilentlyContinue)

        # A party tomorrow evening, for all locations: inside every order period.
        $start = (Get-Date).Date.AddDays(1).AddHours(18)
        $script:labParty = New-PSBarActivity -Name "Labtest feest $([guid]::NewGuid().ToString('N').Substring(0, 6))" -Type 'Feest' -Start $start -End $start.AddHours(5) -Confirm:$false
        $labParty = $script:labParty

        $after = @(Get-PSBarOrderProposal -IncludeZero -WarningAction SilentlyContinue)

        $raised = @(foreach ($line in $after) {
                $old = $before | Where-Object { ($_.LocationId -eq $line.LocationId) -and ($_.ProductId -eq $line.ProductId) } | Select-Object -First 1
                if (($null -ne $old) -and ($line.TargetStock -gt $old.TargetStock)) { $line }
            })

        $before.Count | Should -BeGreaterThan 0
        $raised.Count | Should -BeGreaterThan 0 -Because 'a party with a factor above 1 raises the target stock of the products with consumption'
        @($raised | Where-Object { $_.PlannedActivities -like "*$($labParty.Name)*" }).Count | Should -Be $raised.Count
        @($after | Where-Object { $_.Reason -eq 'Activity' }).Count | Should -BeGreaterThan 0 -Because 'at least one product needs more packs for the party'
    }
}
