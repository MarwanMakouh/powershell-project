BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force
}

Describe 'Write-PSBarLog' {
    BeforeEach {
        # A test must never write to the real event log.
        Mock -ModuleName PSBar -CommandName Write-PSBarEventLogEntry -MockWith { }
    }

    It 'writes one tab-separated line to the daily log file' {
        Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith {
            @{ LogLevel = 'Info'; LogPath = 'TestDrive:\logs-file'; EventLogSource = 'PSBar' }
        }

        InModuleScope PSBar { Write-PSBarLog -Message 'hello world' -Level Info -Source 'UnitTest' }

        $files = @(Get-ChildItem -Path 'TestDrive:\logs-file' -Filter 'psbar-*.log')
        $files.Count | Should -Be 1
        $files[0].Name | Should -Match '^psbar-\d{4}-\d{2}-\d{2}\.log$'

        $lines = @(Get-Content -Path $files[0].FullName -Encoding UTF8)
        $lines.Count | Should -Be 1
        $fields = $lines[0] -split "`t"
        $fields.Count | Should -Be 6
        $fields[0] | Should -Match '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$'
        $fields[1] | Should -Be 'INFO'
        $fields[3] | Should -Be ([Environment]::MachineName)
        $fields[4] | Should -Be 'UnitTest'
        $fields[5] | Should -Be 'hello world'
    }

    It 'skips messages below LogLevel' {
        Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith {
            @{ LogLevel = 'Warning'; LogPath = 'TestDrive:\logs-level'; EventLogSource = 'PSBar' }
        }

        InModuleScope PSBar {
            Write-PSBarLog -Message 'not logged' -Level Info -Source 'UnitTest'
            Write-PSBarLog -Message 'logged' -Level Warning -Source 'UnitTest' -WarningAction SilentlyContinue
        }

        $lines = @(Get-ChildItem -Path 'TestDrive:\logs-level' -Filter 'psbar-*.log' | Get-Content -Encoding UTF8)
        $lines.Count | Should -Be 1
        ($lines[0] -split "`t")[1] | Should -Be 'WARNING'
        ($lines[0] -split "`t")[5] | Should -Be 'logged'
    }

    It 'gives one warning and no error when the log file cannot be written' {
        Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith {
            @{ LogLevel = 'Info'; LogPath = 'TestDrive:\logs-fail'; EventLogSource = 'PSBar' }
        }
        Mock -ModuleName PSBar -CommandName Add-Content -MockWith { throw 'Disk is full' }

        InModuleScope PSBar {
            # If Write-PSBarLog threw, this test would fail here.
            $logWarnings = $null
            Write-PSBarLog -Message 'x' -Level Info -Source 'UnitTest' -WarningVariable logWarnings -WarningAction SilentlyContinue
            @($logWarnings).Count | Should -Be 1
            "$($logWarnings[0])" | Should -BeLike '*Disk is full*'
        }
        Should -Invoke -ModuleName PSBar -CommandName Add-Content -Times 1 -Exactly
    }

    It 'writes Warning messages to the event log' {
        Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith {
            @{ LogLevel = 'Info'; LogPath = 'TestDrive:\logs-event'; EventLogSource = 'PSBar' }
        }

        InModuleScope PSBar { Write-PSBarLog -Message 'event warning' -Level Warning -Source 'UnitTest' -WarningAction SilentlyContinue }

        Should -Invoke -ModuleName PSBar -CommandName Write-PSBarEventLogEntry -Times 1 -Exactly -ParameterFilter {
            ($Level -eq 'Warning') -and ($Source -eq 'PSBar') -and ($Message -like 'event warning*')
        }
    }

    It 'writes Error messages to the event log' {
        Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith {
            @{ LogLevel = 'Info'; LogPath = 'TestDrive:\logs-event'; EventLogSource = 'PSBar' }
        }

        InModuleScope PSBar { Write-PSBarLog -Message 'event error' -Level Error -Source 'UnitTest' }

        Should -Invoke -ModuleName PSBar -CommandName Write-PSBarEventLogEntry -Times 1 -Exactly -ParameterFilter {
            ($Level -eq 'Error') -and ($Message -like 'event error*')
        }
    }

    It 'does not write Info messages to the event log' {
        Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith {
            @{ LogLevel = 'Info'; LogPath = 'TestDrive:\logs-event'; EventLogSource = 'PSBar' }
        }

        InModuleScope PSBar { Write-PSBarLog -Message 'just info' -Level Info -Source 'UnitTest' }

        Should -Invoke -ModuleName PSBar -CommandName Write-PSBarEventLogEntry -Times 0 -Exactly
    }

    It 'does not use Write-Error for Error messages' {
        Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith {
            @{ LogLevel = 'Info'; LogPath = 'TestDrive:\logs-error'; EventLogSource = 'PSBar' }
        }

        InModuleScope PSBar {
            $logErrors = $null
            Write-PSBarLog -Message 'an error' -Level Error -Source 'UnitTest' -ErrorVariable logErrors
            @($logErrors).Count | Should -Be 0
        }
    }
}
