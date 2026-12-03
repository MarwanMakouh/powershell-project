BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force
}

Describe 'Get-PSBarSyncLog' -Tag 'Integration' {
    BeforeAll {
        $centralData = Join-Path -Path $TestDrive -ChildPath 'central'
        $logPath     = Join-Path -Path $TestDrive -ChildPath 'logs'

        # The test user is a Manager; the real event log is never used.
        Mock -ModuleName PSBar -CommandName Get-PSBarIdentityGroup -MockWith { 'BAR\PSBar-Managers' }
        Mock -ModuleName PSBar -CommandName Write-PSBarEventLogEntry -MockWith { }

        # A central host: configuration in the module's cache, a fresh database.
        InModuleScope PSBar -Parameters @{ DataPath = $centralData; LogPath = $logPath } {
            $script:PSBarConfig = @{
                HostRole                  = 'Central'
                LocationName              = ''
                LocationId                = ''
                DataPath                  = $DataPath
                LogPath                   = $LogPath
                LogLevel                  = 'Error'
                EventLogSource            = 'PSBar'
                ThrottleLimit             = 5
                ClockSkewThresholdSeconds = 120
                SyncBatchSize             = 500
                StaleSyncHours            = 26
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
        $null = Initialize-PSBarDatabase -Path (Join-Path -Path $centralData -ChildPath 'psbar.db')

        # Two locations and five sync runs, inserted out of time order on purpose.
        InModuleScope PSBar {
            $cafe = [guid]::NewGuid().ToString()
            $afd1 = [guid]::NewGuid().ToString()
            $insertLocation = 'INSERT INTO Location (Id, Name, HostName, Active) VALUES (@Id, @Name, @HostName, 1);'
            $null = Invoke-PSBarQuery -As NonQuery -Query $insertLocation -SqlParameters @{ Id = $cafe; Name = 'Cafetaria'; HostName = 'PSBAR-CAFE' }
            $null = Invoke-PSBarQuery -As NonQuery -Query $insertLocation -SqlParameters @{ Id = $afd1; Name = 'Afdelingsbar'; HostName = 'PSBAR-AFD1' }

            $insertRun = 'INSERT INTO SyncLog (Id, LocationId, StartedUtc, EndedUtc, RowsPulled, Status, ClockSkewSec, CountsPulled, DeliveriesPulled, RowsRejected, Message) ' +
                         'VALUES (@Id, @LocationId, @StartedUtc, @EndedUtc, @RowsPulled, @Status, @ClockSkewSec, @CountsPulled, @DeliveriesPulled, @RowsRejected, @Message);'
            foreach ($run in @(
                    @{ LocationId = $cafe; StartedUtc = '2026-12-02T02:00:00Z'; Status = 'Failed';    CountsPulled = 0; DeliveriesPulled = 0; RowsRejected = 0; ClockSkewSec = $null; Message = 'Connecting to PSBAR-CAFE failed.' }
                    @{ LocationId = $cafe; StartedUtc = '2026-12-01T02:00:00Z'; Status = 'Succeeded'; CountsPulled = 2; DeliveriesPulled = 5; RowsRejected = 0; ClockSkewSec = 1;     Message = $null }
                    @{ LocationId = $afd1; StartedUtc = '2026-12-01T02:01:00Z'; Status = 'Succeeded'; CountsPulled = 1; DeliveriesPulled = 3; RowsRejected = 1; ClockSkewSec = -2;    Message = '1 row rejected.' }
                    @{ LocationId = $afd1; StartedUtc = '2026-12-02T02:01:00Z'; Status = 'Succeeded'; CountsPulled = 0; DeliveriesPulled = 1; RowsRejected = 0; ClockSkewSec = 0;     Message = $null }
                    @{ LocationId = $cafe; StartedUtc = '2026-12-03T02:00:00Z'; Status = 'Succeeded'; CountsPulled = 3; DeliveriesPulled = 2; RowsRejected = 0; ClockSkewSec = 2;     Message = $null }
                )) {
                $run.Id         = [guid]::NewGuid().ToString()
                $run.EndedUtc   = $run.StartedUtc
                $run.RowsPulled = $run.CountsPulled + $run.DeliveriesPulled
                # $null must become DBNull to be stored as NULL, as in the module.
                foreach ($key in @($run.Keys)) { $run[$key] = ConvertTo-PSBarDbValue -Value $run[$key] }
                $null = Invoke-PSBarQuery -As NonQuery -Query $insertRun -SqlParameters $run
            }
        }
    }

    AfterAll {
        # Release SQLite file handles before Pester deletes TestDrive (see Database.Tests.ps1).
        [GC]::Collect()
        [GC]::WaitForPendingFinalizers()
        [GC]::Collect()
    }

    It 'returns every run, oldest first, as PSBar.SyncLogEntry' {
        $runs = @(Get-PSBarSyncLog)

        $runs.Count | Should -Be 5
        ($runs | ForEach-Object { $_.StartedUtc }) -join ',' |
            Should -Be '2026-12-01T02:00:00Z,2026-12-01T02:01:00Z,2026-12-02T02:00:00Z,2026-12-02T02:01:00Z,2026-12-03T02:00:00Z'
        $runs[0].PSObject.TypeNames | Should -Contain 'PSBar.SyncLogEntry'
        $runs[0].Location | Should -Be 'Cafetaria'
        $runs[0].CountsPulled | Should -Be 2
        $runs[0].DeliveriesPulled | Should -Be 5
        $runs[0].RowsPulled | Should -Be 7
        $runs[0].ClockSkewSec | Should -Be 1
        $runs[0].Message | Should -BeNullOrEmpty
    }

    It 'keeps an empty ClockSkewSec empty, not 0' {
        $failed = Get-PSBarSyncLog -Status Failed

        $failed.ClockSkewSec | Should -BeNullOrEmpty
        $failed.Message | Should -Be 'Connecting to PSBAR-CAFE failed.'
    }

    It 'filters on location, also with a wildcard' {
        @(Get-PSBarSyncLog -Location 'Cafetaria').Count | Should -Be 3
        @(Get-PSBarSyncLog -Location 'afd*').Count | Should -Be 2
        @(Get-PSBarSyncLog -Location 'afd*' | Where-Object { $_.Location -ne 'Afdelingsbar' }).Count | Should -Be 0
    }

    It 'warns and returns nothing for an unknown location' {
        $runs = @(Get-PSBarSyncLog -Location 'Kantine' -WarningVariable warnings -WarningAction SilentlyContinue)

        $runs.Count | Should -Be 0
        $warnings | Should -BeLike "*No location matches 'Kantine'*"
    }

    It 'filters on status' {
        @(Get-PSBarSyncLog -Status Succeeded).Count | Should -Be 4
        @(Get-PSBarSyncLog -Status Running).Count | Should -Be 0
    }

    It 'returns the newest N runs, still oldest first' {
        $runs = @(Get-PSBarSyncLog -Last 2)

        $runs.Count | Should -Be 2
        $runs[0].StartedUtc | Should -Be '2026-12-02T02:01:00Z'
        $runs[1].StartedUtc | Should -Be '2026-12-03T02:00:00Z'
    }

    It 'returns only the runs that started at or after -Since (in UTC)' {
        $since = [DateTime]::new(2026, 12, 2, 2, 0, 0, [DateTimeKind]::Utc)

        $runs = @(Get-PSBarSyncLog -Since $since)

        $runs.Count | Should -Be 3
        @($runs | Where-Object { $_.StartedUtc -lt '2026-12-02T02:00:00Z' }).Count | Should -Be 0
    }

    It 'combines the filters' {
        $runs = @(Get-PSBarSyncLog -Location 'Cafetaria' -Status Succeeded -Last 1)

        $runs.Count | Should -Be 1
        $runs[0].StartedUtc | Should -Be '2026-12-03T02:00:00Z'
        $runs[0].CountsPulled | Should -Be 3
    }

    It 'treats a location name with SQL in it as a plain name' {
        $runs = @(Get-PSBarSyncLog -Location "x' OR '1'='1" -WarningAction SilentlyContinue)

        $runs.Count | Should -Be 0
    }

    It 'shows the agreed columns in the default table view' {
        # A wide line, so no column is cut off by the width of the console.
        $table = Get-PSBarSyncLog -Last 1 | Format-Table | Out-String -Width 200

        foreach ($column in 'StartedUtc', 'Location', 'Status', 'CountsPulled', 'DeliveriesPulled', 'RowsRejected', 'ClockSkewSec') {
            $table | Should -BeLike "*$column*"
        }
        $table | Should -Not -BeLike '*LocationId*'
        $table | Should -Not -BeLike '*Message*'
    }
}

Describe 'Get-PSBarSyncLog conditions' {
    It 'refuses to run on an endpoint' {
        Mock -ModuleName PSBar -CommandName Assert-PSBarHostRole -MockWith { throw 'This command runs on the central host only.' }
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -MockWith { }

        { Get-PSBarSyncLog } | Should -Throw -ExpectedMessage '*central host*'
        Should -Invoke -ModuleName PSBar -CommandName Invoke-PSBarQuery -Times 0 -Exactly
    }

    It 'refuses without the Manager role' {
        Mock -ModuleName PSBar -CommandName Assert-PSBarHostRole -MockWith { }
        Mock -ModuleName PSBar -CommandName Assert-PSBarPermission -MockWith { throw 'Access denied: this action needs the role Manager.' }
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -MockWith { }

        { Get-PSBarSyncLog } | Should -Throw -ExpectedMessage '*Manager*'
        Should -Invoke -ModuleName PSBar -CommandName Invoke-PSBarQuery -Times 0 -Exactly
    }
}
