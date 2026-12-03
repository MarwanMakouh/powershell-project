BeforeAll {
    $repoRoot    = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    $examplePath = Join-Path -Path $repoRoot -ChildPath 'Config\PSBar.config.example.psd1'
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force
}

Describe 'Example configuration' {
    It 'loads with Get-PSBarConfig and is valid' {
        $config = Get-PSBarConfig -Path $examplePath -Force
        $config | Should -BeOfType [hashtable]
        $config.HostRole | Should -Be 'Central'
        $config.Endpoints.Count | Should -Be 2
        # %ProgramData% is expanded when the file is loaded.
        $config.DataPath | Should -Not -BeLike '*%*'
        $config.SyncBatchSize | Should -Be 500
        $config.StaleSyncHours | Should -Be 26
        $config.ServiceAccount | Should -Be 'BAR\svc-psbar'
        $config.ExportPath | Should -Not -BeLike '*%*'
    }

    It 'fills in the defaults of the optional keys for an older file without them' {
        # A configuration written before SyncBatchSize and StaleSyncHours existed.
        $lines = Get-Content -Path $examplePath | Where-Object { $_ -notmatch '^\s*(SyncBatchSize|StaleSyncHours)\s*=' }
        $olderFile = Join-Path -Path $TestDrive -ChildPath 'older.psd1'
        Set-Content -Path $olderFile -Value $lines
        (Import-PowerShellDataFile -Path $olderFile).ContainsKey('SyncBatchSize') | Should -BeFalse

        $config = Get-PSBarConfig -Path $olderFile -Force

        $config.SyncBatchSize | Should -Be 500
        $config.StaleSyncHours | Should -Be 26
    }

    It 'fills in ExportPath, expanded, and no ServiceAccount for an older file without them' {
        $lines = Get-Content -Path $examplePath | Where-Object { $_ -notmatch '^\s*(ExportPath|ServiceAccount)\s*=' }
        $olderFile = Join-Path -Path $TestDrive -ChildPath 'older-export.psd1'
        Set-Content -Path $olderFile -Value $lines

        $config = Get-PSBarConfig -Path $olderFile -Force

        $config.ExportPath | Should -Be (Join-Path -Path $env:ProgramData -ChildPath 'PSBar\export')
        $config.ContainsKey('ServiceAccount') | Should -BeFalse
    }
}

Describe 'Test-PSBarConfig' {
    It 'accepts the example configuration' {
        InModuleScope PSBar -Parameters @{ ExamplePath = $examplePath } {
            $config = Import-PowerShellDataFile -Path $ExamplePath
            Test-PSBarConfig -Config $config | Should -BeTrue
        }
    }

    It 'names a missing required key in the error' {
        InModuleScope PSBar -Parameters @{ ExamplePath = $examplePath } {
            $config = Import-PowerShellDataFile -Path $ExamplePath
            $config.Remove('LogLevel')
            { Test-PSBarConfig -Config $config -ErrorAction Stop } |
                Should -Throw -ExpectedMessage "*Key 'LogLevel' is missing*"
        }
    }

    It 'rejects an invalid HostRole' {
        InModuleScope PSBar -Parameters @{ ExamplePath = $examplePath } {
            $config = Import-PowerShellDataFile -Path $ExamplePath
            $config.HostRole = 'Centrall'
            { Test-PSBarConfig -Config $config -ErrorAction Stop } |
                Should -Throw -ExpectedMessage "*'HostRole' has invalid value 'Centrall'*"
        }
    }

    It 'rejects an Endpoint without LocationName' {
        InModuleScope PSBar -Parameters @{ ExamplePath = $examplePath } {
            $config = Import-PowerShellDataFile -Path $ExamplePath
            $config.HostRole     = 'Endpoint'
            $config.LocationName = ''
            { Test-PSBarConfig -Config $config -ErrorAction Stop } |
                Should -Throw -ExpectedMessage "*'LocationName' must be filled in*"
        }
    }

    It 'accepts an Endpoint with LocationName and a LocationId GUID' {
        InModuleScope PSBar -Parameters @{ ExamplePath = $examplePath } {
            $config = Import-PowerShellDataFile -Path $ExamplePath
            $config.HostRole     = 'Endpoint'
            $config.LocationName = 'Cafetaria'
            $config.LocationId   = [guid]::NewGuid().ToString()
            Test-PSBarConfig -Config $config | Should -BeTrue
        }
    }

    It 'rejects an Endpoint without LocationId' {
        InModuleScope PSBar -Parameters @{ ExamplePath = $examplePath } {
            $config = Import-PowerShellDataFile -Path $ExamplePath
            $config.HostRole     = 'Endpoint'
            $config.LocationName = 'Cafetaria'
            $config.LocationId   = ''
            { Test-PSBarConfig -Config $config -ErrorAction Stop } |
                Should -Throw -ExpectedMessage "*'LocationId' must be filled in*"
        }
    }

    It 'rejects a LocationId that is not a GUID' {
        InModuleScope PSBar -Parameters @{ ExamplePath = $examplePath } {
            $config = Import-PowerShellDataFile -Path $ExamplePath
            $config.LocationId = 'cafetaria-1'
            { Test-PSBarConfig -Config $config -ErrorAction Stop } |
                Should -Throw -ExpectedMessage "*'LocationId' has invalid value 'cafetaria-1'*"
        }
    }

    It 'rejects an empty Categories list' {
        InModuleScope PSBar -Parameters @{ ExamplePath = $examplePath } {
            $config = Import-PowerShellDataFile -Path $ExamplePath
            $config.Categories = @()
            { Test-PSBarConfig -Config $config -ErrorAction Stop } |
                Should -Throw -ExpectedMessage "*'Categories' must contain at least one category*"
        }
    }

    It 'accepts a configuration without the optional keys' {
        InModuleScope PSBar -Parameters @{ ExamplePath = $examplePath } {
            $config = Import-PowerShellDataFile -Path $ExamplePath
            $config.Remove('SyncBatchSize')
            $config.Remove('StaleSyncHours')
            Test-PSBarConfig -Config $config -WarningAction SilentlyContinue | Should -BeTrue
        }
    }

    It 'rejects a SyncBatchSize of <Value>' -ForEach @(
        @{ Value = 0 }
        @{ Value = 10001 }
        @{ Value = '500' }
    ) {
        InModuleScope PSBar -Parameters @{ ExamplePath = $examplePath; Value = $Value } {
            $config = Import-PowerShellDataFile -Path $ExamplePath
            $config.SyncBatchSize = $Value
            { Test-PSBarConfig -Config $config -ErrorAction Stop } |
                Should -Throw -ExpectedMessage "*Key 'SyncBatchSize' must be a whole number from 1 to 10000*"
        }
    }

    It 'rejects a BackupRetentionDays of <Value>' -ForEach @(
        @{ Value = 0 }
        @{ Value = 366 }
        @{ Value = '7' }
    ) {
        InModuleScope PSBar -Parameters @{ ExamplePath = $examplePath; Value = $Value } {
            $config = Import-PowerShellDataFile -Path $ExamplePath
            $config.BackupRetentionDays = $Value
            { Test-PSBarConfig -Config $config -ErrorAction Stop } |
                Should -Throw -ExpectedMessage "*Key 'BackupRetentionDays' must be a whole number from 1 to 365*"
        }
    }

    It 'gives BackupRetentionDays the default 7 when it is missing' {
        InModuleScope PSBar { (Get-PSBarConfigDefault).BackupRetentionDays | Should -Be 7 }
    }

    It 'rejects a StaleSyncHours of <Value>' -ForEach @(
        @{ Value = 0 }
        @{ Value = 8761 }
        @{ Value = $null }
    ) {
        InModuleScope PSBar -Parameters @{ ExamplePath = $examplePath; Value = $Value } {
            $config = Import-PowerShellDataFile -Path $ExamplePath
            $config.StaleSyncHours = $Value
            { Test-PSBarConfig -Config $config -ErrorAction Stop } |
                Should -Throw -ExpectedMessage "*Key 'StaleSyncHours' must be a whole number from 1 to 8760*"
        }
    }

    It 'does not warn about the optional keys as unknown keys' {
        InModuleScope PSBar -Parameters @{ ExamplePath = $examplePath } {
            $config = Import-PowerShellDataFile -Path $ExamplePath
            $null = Test-PSBarConfig -Config $config -WarningVariable warnings -WarningAction SilentlyContinue
            @($warnings).Count | Should -Be 0
        }
    }

    Context 'ServiceAccount and ExportPath' {
        It 'accepts a configuration without ServiceAccount' {
            InModuleScope PSBar -Parameters @{ ExamplePath = $examplePath } {
                $config = Import-PowerShellDataFile -Path $ExamplePath
                $config.Remove('ServiceAccount')
                Test-PSBarConfig -Config $config | Should -BeTrue
            }
        }

        It 'rejects a ServiceAccount that is not DOMAIN\name: <Value>' -ForEach @(
            @{ Value = 'svc-psbar' }
            @{ Value = 'BAR\' }
            @{ Value = 'BAR\svc\psbar' }
            @{ Value = ' BAR\svc-psbar' }
        ) {
            InModuleScope PSBar -Parameters @{ ExamplePath = $examplePath; Value = $Value } {
                $config = Import-PowerShellDataFile -Path $ExamplePath
                $config.ServiceAccount = $Value
                { Test-PSBarConfig -Config $config -ErrorAction Stop } |
                    Should -Throw -ExpectedMessage "*'ServiceAccount' must be an account as DOMAIN\name*"
            }
        }

        It 'rejects an empty ExportPath' {
            InModuleScope PSBar -Parameters @{ ExamplePath = $examplePath } {
                $config = Import-PowerShellDataFile -Path $ExamplePath
                $config.ExportPath = ''
                { Test-PSBarConfig -Config $config -ErrorAction Stop } |
                    Should -Throw -ExpectedMessage "*'ExportPath' must be a folder*"
            }
        }
    }

    Context 'ScheduleTime and ProposalDays' {
        It 'fills in 02:30 and Monday for an older file without them' {
            InModuleScope PSBar -Parameters @{ ExamplePath = $ExamplePath } {
                $defaults = Get-PSBarConfigDefault
                $defaults.ScheduleTime | Should -Be '02:30'
                @($defaults.ProposalDays) | Should -Be @('Monday')
            }
        }

        It 'rejects a ScheduleTime that is not HH:mm: <Value>' -ForEach @(
            @{ Value = '2:30' }
            @{ Value = '24:00' }
            @{ Value = '02:60' }
            @{ Value = '02.30' }
        ) {
            InModuleScope PSBar -Parameters @{ ExamplePath = $ExamplePath; Value = $Value } {
                $config = Import-PowerShellDataFile -Path $ExamplePath
                $config.ScheduleTime = $Value
                { Test-PSBarConfig -Config $config -ErrorAction Stop } |
                    Should -Throw -ExpectedMessage "*'ScheduleTime' must be a time as HH:mm*"
            }
        }

        It 'accepts several proposal days and an empty list' {
            InModuleScope PSBar -Parameters @{ ExamplePath = $ExamplePath } {
                $config = Import-PowerShellDataFile -Path $ExamplePath
                $config.ProposalDays = @('Monday', 'Thursday')
                Test-PSBarConfig -Config $config | Should -BeTrue
                $config.ProposalDays = @()
                Test-PSBarConfig -Config $config | Should -BeTrue
            }
        }

        It 'rejects an unknown day, a day twice and a single text instead of a list' {
            InModuleScope PSBar -Parameters @{ ExamplePath = $ExamplePath } {
                $config = Import-PowerShellDataFile -Path $ExamplePath
                $config.ProposalDays = @('Maandag')
                { Test-PSBarConfig -Config $config -ErrorAction Stop } | Should -Throw -ExpectedMessage "*'Maandag' is not a day*"
                $config.ProposalDays = @('Monday', 'Monday')
                { Test-PSBarConfig -Config $config -ErrorAction Stop } | Should -Throw -ExpectedMessage "*'Monday' appears more than once*"
                $config.ProposalDays = 'Monday'
                { Test-PSBarConfig -Config $config -ErrorAction Stop } | Should -Throw -ExpectedMessage "*'ProposalDays' must be a list*"
            }
        }
    }

    Context 'Mail' {
        It 'accepts an older Mail section with only SmtpServer, Port and From' {
            InModuleScope PSBar -Parameters @{ ExamplePath = $ExamplePath } {
                $config = Import-PowerShellDataFile -Path $ExamplePath
                $config.Mail = @{ SmtpServer = 'smtp.bar.lab'; Port = 25; From = 'psbar@bar.lab' }
                Test-PSBarConfig -Config $config | Should -BeTrue
            }
        }

        It 'accepts PickupDirectory without SmtpServer and Port' {
            InModuleScope PSBar -Parameters @{ ExamplePath = $ExamplePath } {
                $config = Import-PowerShellDataFile -Path $ExamplePath
                $config.Mail = @{ DeliveryMethod = 'PickupDirectory'; PickupDirectory = 'C:\PSBar\mail'; From = 'psbar@bar.lab' }
                Test-PSBarConfig -Config $config | Should -BeTrue
            }
        }

        It 'rejects an invalid DeliveryMethod' {
            InModuleScope PSBar -Parameters @{ ExamplePath = $ExamplePath } {
                $config = Import-PowerShellDataFile -Path $ExamplePath
                $config.Mail.DeliveryMethod = 'Pigeon'
                { Test-PSBarConfig -Config $config -ErrorAction Stop } |
                    Should -Throw -ExpectedMessage "*'Mail.DeliveryMethod' has invalid value 'Pigeon'*"
            }
        }

        It 'rejects PickupDirectory without the folder' {
            InModuleScope PSBar -Parameters @{ ExamplePath = $ExamplePath } {
                $config = Import-PowerShellDataFile -Path $ExamplePath
                $config.Mail = @{ DeliveryMethod = 'PickupDirectory'; From = 'psbar@bar.lab' }
                { Test-PSBarConfig -Config $config -ErrorAction Stop } |
                    Should -Throw -ExpectedMessage "*'Mail.PickupDirectory' must be the folder*"
            }
        }

        It 'rejects Smtp without SmtpServer' {
            InModuleScope PSBar -Parameters @{ ExamplePath = $ExamplePath } {
                $config = Import-PowerShellDataFile -Path $ExamplePath
                $config.Mail.Remove('SmtpServer')
                { Test-PSBarConfig -Config $config -ErrorAction Stop } |
                    Should -Throw -ExpectedMessage "*'Mail.SmtpServer' is missing*"
            }
        }

        It 'rejects a To that is not a mail address' {
            InModuleScope PSBar -Parameters @{ ExamplePath = $ExamplePath } {
                $config = Import-PowerShellDataFile -Path $ExamplePath
                $config.Mail.To = 'de manager'
                { Test-PSBarConfig -Config $config -ErrorAction Stop } |
                    Should -Throw -ExpectedMessage "*'Mail.To' must be one mail address*"
            }
        }

        It 'accepts a CredentialName and rejects a name with a path in it' {
            InModuleScope PSBar -Parameters @{ ExamplePath = $ExamplePath } {
                $config = Import-PowerShellDataFile -Path $ExamplePath
                $config.Mail.CredentialName = 'smtp'
                Test-PSBarConfig -Config $config | Should -BeTrue

                $config.Mail.CredentialName = '..\smtp'
                { Test-PSBarConfig -Config $config -ErrorAction Stop } |
                    Should -Throw -ExpectedMessage "*'Mail.CredentialName' must be the name of a credential*"
            }
        }

        It 'rejects a UseSsl that is not $true or $false' {
            InModuleScope PSBar -Parameters @{ ExamplePath = $ExamplePath } {
                $config = Import-PowerShellDataFile -Path $ExamplePath
                $config.Mail.UseSsl = 'yes'
                { Test-PSBarConfig -Config $config -ErrorAction Stop } |
                    Should -Throw -ExpectedMessage "*'Mail.UseSsl' must be*"
            }
        }
    }

    It 'rejects a duplicate category, also with different capitals' {
        InModuleScope PSBar -Parameters @{ ExamplePath = $examplePath } {
            $config = Import-PowerShellDataFile -Path $ExamplePath
            $config.Categories = @('Bier', 'Wijn', 'bier')
            { Test-PSBarConfig -Config $config -ErrorAction Stop } |
                Should -Throw -ExpectedMessage "*'bier' appears more than once*"
        }
    }
}

Describe 'Resolve-PSBarConfigPath search order' {
    BeforeAll {
        $pathFile    = Join-Path -Path $TestDrive -ChildPath 'from-path.psd1'
        $envFile     = Join-Path -Path $TestDrive -ChildPath 'from-env.psd1'
        $programData = Join-Path -Path $TestDrive -ChildPath 'ProgramData'
        $defaultFile = Join-Path -Path $programData -ChildPath 'PSBar\PSBar.config.psd1'
        $null = New-Item -Path (Split-Path -Path $defaultFile -Parent) -ItemType Directory -Force
        foreach ($file in $pathFile, $envFile, $defaultFile) {
            Set-Content -Path $file -Value '@{}'
        }
    }

    BeforeEach {
        $savedConfigVariable = $env:PSBAR_CONFIG
        $savedProgramData    = $env:ProgramData
        $env:ProgramData     = $programData
    }

    AfterEach {
        $env:PSBAR_CONFIG = $savedConfigVariable
        $env:ProgramData  = $savedProgramData
    }

    It 'uses -Path first' {
        $env:PSBAR_CONFIG = $envFile
        InModuleScope PSBar -Parameters @{ PathFile = $pathFile } { Resolve-PSBarConfigPath -Path $PathFile } |
            Should -Be $pathFile
    }

    It 'uses PSBAR_CONFIG when -Path is not given' {
        $env:PSBAR_CONFIG = $envFile
        InModuleScope PSBar { Resolve-PSBarConfigPath } | Should -Be $envFile
    }

    It 'falls back to PSBAR_CONFIG when the -Path file does not exist' {
        $env:PSBAR_CONFIG = $envFile
        $missing = Join-Path -Path $TestDrive -ChildPath 'missing.psd1'
        InModuleScope PSBar -Parameters @{ Missing = $missing } {
            Resolve-PSBarConfigPath -Path $Missing -WarningAction SilentlyContinue
        } | Should -Be $envFile
    }

    It 'uses ProgramData when neither -Path nor PSBAR_CONFIG is set' {
        $env:PSBAR_CONFIG = $null
        InModuleScope PSBar { Resolve-PSBarConfigPath } | Should -Be $defaultFile
    }

    It 'throws and lists the locations when no file is found' {
        $env:PSBAR_CONFIG = $null
        $env:ProgramData  = Join-Path -Path $TestDrive -ChildPath 'EmptyProgramData'
        InModuleScope PSBar {
            { Resolve-PSBarConfigPath } | Should -Throw -ExpectedMessage '*No PSBar configuration file found*PSBAR_CONFIG*'
        }
    }
}

Describe 'ConvertTo-PSBarPsd1' {
    It 'round-trips through Import-PowerShellDataFile, including single quotes' {
        InModuleScope PSBar -Parameters @{ OutFile = (Join-Path -Path $TestDrive -ChildPath 'roundtrip.psd1') } {
            $original = @{
                Quote            = "Bart's bar"
                Typographic      = 'It' + [char]0x2019 + 's'
                Literal          = 'C:\$data `n'
                Number           = 5
                Ratio            = 1.5
                Enabled          = $true
                Disabled         = $false
                Empty            = ''
                List             = @('a', "b'c")
                Single           = @('only')
                None             = @()
                Nested           = @{ Port = 25; Inner = @{ Deep = 'x' } }
                Endpoints        = @(
                    @{ HostName = 'PSBAR-CAFE'; LocationName = 'Cafetaria' },
                    @{ HostName = 'PSBAR-AFD1'; LocationName = 'Afdelingsbar' }
                )
                'Key with space' = 'value'
            }

            Set-Content -Path $OutFile -Value (ConvertTo-PSBarPsd1 -InputObject $original) -Encoding UTF8
            $copy = Import-PowerShellDataFile -Path $OutFile

            $copy.Quote       | Should -BeExactly "Bart's bar"
            $copy.Typographic | Should -BeExactly $original.Typographic
            $copy.Literal     | Should -BeExactly 'C:\$data `n'
            $copy.Number      | Should -Be 5
            $copy.Ratio       | Should -Be 1.5
            $copy.Enabled     | Should -BeTrue
            $copy.Disabled    | Should -BeFalse
            $copy.Empty       | Should -BeExactly ''
            ($copy.Single -is [array]) | Should -BeTrue
            $copy.Single.Count | Should -Be 1
            ($copy.None -is [array]) | Should -BeTrue
            $copy.None.Count   | Should -Be 0
            $copy.Nested.Inner.Deep | Should -Be 'x'
            $copy.Endpoints[1].LocationName | Should -Be 'Afdelingsbar'
            $copy['Key with space'] | Should -Be 'value'

            # The whole structure is the same: converting both gives the same text.
            ConvertTo-PSBarPsd1 -InputObject $copy | Should -BeExactly (ConvertTo-PSBarPsd1 -InputObject $original)
        }
    }
}
