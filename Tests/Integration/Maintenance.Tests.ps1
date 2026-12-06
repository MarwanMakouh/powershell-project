BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

    $savedProgramData = $env:ProgramData

    # A fresh host for one block of tests: $env:ProgramData (backup and runs
    # folders), the configuration in the module's cache and a database with
    # one location and three products.
    function Initialize-TestHost {
        param ([string]$Root)
        $env:ProgramData = Join-Path -Path $Root -ChildPath 'ProgramData'
        $null = New-Item -Path $env:ProgramData -ItemType Directory -Force
        $dataPath = Join-Path -Path $Root -ChildPath 'data'
        $logPath  = Join-Path -Path $Root -ChildPath 'logs'
        $null = New-Item -Path $logPath -ItemType Directory -Force
        InModuleScope PSBar -Parameters @{ DataPath = $dataPath; LogPath = $logPath } {
            $script:PSBarConfig = @{
                HostRole = 'Central'; LocationName = ''; LocationId = ''; DataPath = $DataPath; LogPath = $LogPath
                LogLevel = 'Error'; EventLogSource = 'PSBar'; ThrottleLimit = 5; ClockSkewThresholdSeconds = 120
                BackupRetentionDays = 7; Categories = @('Bier'); Endpoints = @()
                Roles = @{ Teller = @('BAR\PSBar-Tellers'); Manager = @('BAR\PSBar-Managers'); Admin = @('BAR\PSBar-Admins') }
                Mail = @{ SmtpServer = 'smtp.bar.lab'; Port = 25; From = 'psbar@bar.lab' }
            }
        }
        $null = Initialize-PSBarDatabase -Path (Join-Path -Path $dataPath -ChildPath 'psbar.db')
        InModuleScope PSBar {
            foreach ($name in @('Kroonpils 25cl', 'Hoppe Blond 33cl', 'Bronwater Plat 50cl')) {
                $null = Invoke-PSBarQuery -As NonQuery -SqlParameters @{ Id = [guid]::NewGuid().ToString(); Name = $name } `
                    -Query "INSERT INTO Product (Id, Name, Category, PackSize, MinStock, Active, UpdatedUtc) VALUES (@Id, @Name, 'Bier', 24, 0, 1, '2026-12-01T07:00:00Z');"
            }
        }
        Join-Path -Path $env:ProgramData -ChildPath 'PSBar\backup'
    }

    function Get-ProductCount {
        param ([string]$DataSource)
        InModuleScope PSBar -Parameters @{ DataSource = $DataSource } {
            $arguments = @{ As = 'Scalar'; Query = 'SELECT COUNT(*) FROM Product;' }
            if ($DataSource) { $arguments['DataSource'] = $DataSource }
            [int](Invoke-PSBarQuery @arguments)
        }
    }

    # Old backup files, as the maintenance of earlier days left them.
    function New-OldBackup {
        param ([string]$Folder, [int]$Count, [int]$DaysOld)
        $null = New-Item -Path $Folder -ItemType Directory -Force
        for ($i = 1; $i -le $Count; $i++) {
            $time = [DateTime]::UtcNow.AddDays(-$DaysOld).AddHours(-$i)
            $file = Join-Path -Path $Folder -ChildPath ('psbar-{0}.db' -f $time.ToString('yyyyMMdd-HHmmss'))
            Set-Content -Path $file -Value 'old backup'
            (Get-Item -Path $file).LastWriteTimeUtc = $time
        }
    }
}

AfterAll {
    $env:ProgramData = $savedProgramData
    InModuleScope PSBar { $script:PSBarConfig = $null }
    [GC]::Collect()
    [GC]::WaitForPendingFinalizers()
    [GC]::Collect()
}

Describe 'Invoke-PSBarMaintenance' -Tag 'Integration' {
    BeforeEach {
        Mock -ModuleName PSBar -CommandName Test-PSBarAdministrator -MockWith { $true }
        Mock -ModuleName PSBar -CommandName Write-PSBarEventLogEntry -MockWith { }
        Mock -ModuleName PSBar -CommandName Write-PSBarLog -MockWith { }
        $global:LASTEXITCODE = $null
        $root = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
        $backupFolder = Initialize-TestHost -Root $root
    }

    AfterEach {
        [GC]::Collect()
        [GC]::WaitForPendingFinalizers()
    }

    It 'makes a backup that is a valid database with the same rows' {
        $result = Invoke-PSBarMaintenance

        $result.Status | Should -Be 'Success'
        $result.IntegrityOk | Should -BeTrue
        $result.BackupPath | Should -BeLike (Join-Path -Path $backupFolder -ChildPath 'psbar-*.db')
        (Split-Path -Path $result.BackupPath -Leaf) | Should -Match '^psbar-\d{8}-\d{6}\.db$'
        $result.BackupSizeBytes | Should -BeGreaterThan 0
        # The same method on Windows PowerShell 5.1 (SQLite 3.8.8) and PowerShell 7.
        $result.BackupMethod | Should -Be 'BackupApi'

        Get-ProductCount -DataSource $result.BackupPath | Should -Be 3
        $check = InModuleScope PSBar -Parameters @{ Backup = $result.BackupPath } {
            @(Invoke-PSBarQuery -DataSource $Backup -Query 'PRAGMA integrity_check;') | ForEach-Object { @($_.PSObject.Properties)[0].Value }
        }
        $check | Should -Be 'ok'
    }

    It 'writes last-maintenance.json and sets exit code 0' {
        $result = Invoke-PSBarMaintenance

        $file = Join-Path -Path $env:ProgramData -ChildPath 'PSBar\runs\last-maintenance.json'
        Test-Path -Path $file | Should -BeTrue
        $saved = Get-Content -Path $file -Raw | ConvertFrom-Json
        $saved.IntegrityOk | Should -BeTrue
        $saved.BackupPath | Should -Be $result.BackupPath
        # On the text: ConvertFrom-Json in PowerShell 7 turns an ISO date into a DateTime.
        Get-Content -Path $file -Raw | Should -Match '"BackupUtc":\s*"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z"'
        $result.ExitCode | Should -Be 0
        $LASTEXITCODE | Should -Be 0
    }

    It 'removes backups older than BackupRetentionDays, but keeps the newest three' {
        New-OldBackup -Folder $backupFolder -Count 5 -DaysOld 30

        $result = Invoke-PSBarMaintenance

        $left = @(Get-ChildItem -Path $backupFolder -Filter 'psbar-*.db')
        $left.Count | Should -Be 3
        $left.FullName | Should -Contain $result.BackupPath
        $result.BackupsRemoved | Should -Be 3
    }

    It 'keeps three backups even when they are all older than the retention' {
        New-OldBackup -Folder $backupFolder -Count 2 -DaysOld 30

        $result = Invoke-PSBarMaintenance

        @(Get-ChildItem -Path $backupFolder -Filter 'psbar-*.db').Count | Should -Be 3
        $result.BackupsRemoved | Should -Be 0
    }

    It 'keeps backups that are younger than the retention' {
        New-OldBackup -Folder $backupFolder -Count 5 -DaysOld 2

        $null = Invoke-PSBarMaintenance

        @(Get-ChildItem -Path $backupFolder -Filter 'psbar-*.db').Count | Should -Be 6
    }

    It 'removes log files older than the retention' {
        $logFolder = Join-Path -Path $root -ChildPath 'logs'
        $oldLog = Join-Path -Path $logFolder -ChildPath 'psbar-2026-10-01.log'
        $newLog = Join-Path -Path $logFolder -ChildPath ('psbar-{0}.log' -f [DateTime]::UtcNow.ToString('yyyy-MM-dd'))
        Set-Content -Path $oldLog -Value 'old'
        Set-Content -Path $newLog -Value 'new'
        (Get-Item -Path $oldLog).LastWriteTimeUtc = [DateTime]::UtcNow.AddDays(-30)

        $result = Invoke-PSBarMaintenance

        Test-Path -Path $oldLog | Should -BeFalse
        Test-Path -Path $newLog | Should -BeTrue
        $result.LogsRemoved | Should -Be 1
    }

    It 'gives Failed, logs an Error and makes no backup when the integrity check fails' {
        New-OldBackup -Folder $backupFolder -Count 5 -DaysOld 30
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -MockWith {
            [PSCustomObject]@{ integrity_check = '*** in database main *** Page 5 is never used' }
        }

        $result = Invoke-PSBarMaintenance

        $result.Status | Should -Be 'Failed'
        $result.IntegrityOk | Should -BeFalse
        $result.BackupPath | Should -BeNullOrEmpty
        $result.ExitCode | Should -Be 2
        $LASTEXITCODE | Should -Be 2
        # The old backups may be the last good ones: none removed.
        @(Get-ChildItem -Path $backupFolder -Filter 'psbar-*.db').Count | Should -Be 5
        Should -Invoke -ModuleName PSBar -CommandName Write-PSBarLog -ParameterFilter {
            ($Level -eq 'Error') -and ($Message -like '*Integrity*Page 5 is never used*')
        }
        Test-Path -Path (Join-Path -Path $env:ProgramData -ChildPath 'PSBar\runs\last-maintenance.json') | Should -BeTrue
    }

    It 'refuses without administrator rights' {
        Mock -ModuleName PSBar -CommandName Test-PSBarAdministrator -MockWith { $false }

        { Invoke-PSBarMaintenance } | Should -Throw -ExpectedMessage '*administrator rights*'
    }
}

Describe 'Restore-PSBarDatabase' -Tag 'Integration' {
    BeforeEach {
        Mock -ModuleName PSBar -CommandName Test-PSBarAdministrator -MockWith { $true }
        Mock -ModuleName PSBar -CommandName Get-PSBarIdentityGroup -MockWith { 'BAR\PSBar-Admins' }
        Mock -ModuleName PSBar -CommandName Write-PSBarEventLogEntry -MockWith { }
        Mock -ModuleName PSBar -CommandName Write-PSBarLog -MockWith { }
        $root = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
        $backupFolder = Initialize-TestHost -Root $root
        # A backup with 3 products, then one product less in the database.
        $backup = (Invoke-PSBarMaintenance).BackupPath
        InModuleScope PSBar { $null = Invoke-PSBarQuery -As NonQuery -Query "DELETE FROM Product WHERE Name = 'Kroonpils 25cl';" }
    }

    AfterEach {
        [GC]::Collect()
        [GC]::WaitForPendingFinalizers()
    }

    It 'puts the data of the newest backup back, and keeps the database before the restore' {
        Get-ProductCount | Should -Be 2

        $result = Restore-PSBarDatabase -Latest -Confirm:$false

        Get-ProductCount | Should -Be 3
        $result.RestoredFrom | Should -Be $backup
        $result.SafetyBackup | Should -BeLike '*-before-restore.db'
        Get-ProductCount -DataSource $result.SafetyBackup | Should -Be 2
        $result.SchemaVersion | Should -BeGreaterThan 0
    }

    It 'puts a given backup back with -BackupPath' {
        $null = Restore-PSBarDatabase -BackupPath $backup -Confirm:$false

        Get-ProductCount | Should -Be 3
    }

    It 'changes nothing under -WhatIf' {
        $null = Restore-PSBarDatabase -Latest -WhatIf

        Get-ProductCount | Should -Be 2
        @(Get-ChildItem -Path $backupFolder -Filter '*-before-restore.db').Count | Should -Be 0
    }

    It 'refuses a backup that is not a healthy database, and changes nothing' {
        $broken = Join-Path -Path $backupFolder -ChildPath 'psbar-broken.db'
        Set-Content -Path $broken -Value 'this is not a database'

        { Restore-PSBarDatabase -BackupPath $broken -Confirm:$false } | Should -Throw
        Get-ProductCount | Should -Be 2
    }

    It 'asks for confirmation: ConfirmImpact is High' {
        $binding = (Get-Command -Name Restore-PSBarDatabase).ScriptBlock.Attributes |
            Where-Object { $_ -is [System.Management.Automation.CmdletBindingAttribute] }

        $binding.ConfirmImpact | Should -Be 'High'
    }

    It 'refuses without the Admin role' {
        Mock -ModuleName PSBar -CommandName Get-PSBarIdentityGroup -MockWith { 'BAR\PSBar-Managers' }

        { Restore-PSBarDatabase -Latest -Confirm:$false } | Should -Throw -ExpectedMessage '*Admin*'
        Get-ProductCount | Should -Be 2
    }
}
