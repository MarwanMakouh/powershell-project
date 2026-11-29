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
