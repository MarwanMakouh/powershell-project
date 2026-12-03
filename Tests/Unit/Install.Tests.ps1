BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

    $moduleVersion = (Import-PowerShellDataFile -Path (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1')).ModuleVersion
    # The example configuration is a valid central configuration with two
    # endpoints: PSBAR-CAFE (Cafetaria) and PSBAR-AFD1 (Afdelingsbar).
    Copy-Item -Path (Join-Path -Path $repoRoot -ChildPath 'Config\PSBar.config.example.psd1') -Destination 'TestDrive:\central.psd1'
}

Describe 'Install-PSBar' {
    BeforeEach {
        # Conditions, configuration and logging.
        Mock -ModuleName PSBar -CommandName Assert-PSBarHostRole -MockWith { }
        Mock -ModuleName PSBar -CommandName Assert-PSBarPermission -MockWith { }
        Mock -ModuleName PSBar -CommandName Resolve-PSBarConfigPath -MockWith { 'TestDrive:\central.psd1' }
        Mock -ModuleName PSBar -CommandName Write-PSBarLog -MockWith { }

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
        Mock -ModuleName PSBar -CommandName Copy-Item -RemoveParameterType 'ToSession' -MockWith { }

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

            Should -Invoke -ModuleName PSBar -CommandName Copy-Item -Times 6 -Exactly
            Should -Invoke -ModuleName PSBar -CommandName Copy-Item -Times 2 -Exactly -ParameterFilter { $Destination -like '*\PSSQLite' }
            Should -Invoke -ModuleName PSBar -CommandName Copy-Item -Times 2 -Exactly -ParameterFilter {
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

            Should -Invoke -ModuleName PSBar -CommandName Copy-Item -Times 0 -Exactly -ParameterFilter { $Destination -like '*\PSSQLite' }
            Should -Invoke -ModuleName PSBar -CommandName Copy-Item -Times 2 -Exactly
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
                $current = (Import-PowerShellDataFile -Path (Join-Path -Path $script:PSBarModuleRoot -ChildPath 'PSBar.psd1')).ModuleVersion
                [PSCustomObject]@{ HostName = 'PSBAR-CAFE'; Ready = $true; PSVersion = '5.1.17763.1'; InstalledVersion = $current; Problems = @() }
            }

            $result = Install-PSBar -ComputerName 'PSBAR-CAFE'

            $result.Status | Should -Be 'UpToDate'
            Should -Invoke -ModuleName PSBar -CommandName New-PSSession -Times 0 -Exactly
            Should -Invoke -ModuleName PSBar -CommandName Register-PSBarLocation -Times 0 -Exactly
        }

        It 'installs the same version again with -Force' {
            Mock -ModuleName PSBar -CommandName Test-PSBarPrerequisite -MockWith {
                $current = (Import-PowerShellDataFile -Path (Join-Path -Path $script:PSBarModuleRoot -ChildPath 'PSBar.psd1')).ModuleVersion
                [PSCustomObject]@{ HostName = 'PSBAR-CAFE'; Ready = $true; PSVersion = '5.1.17763.1'; InstalledVersion = $current; Problems = @() }
            }

            $result = Install-PSBar -ComputerName 'PSBAR-CAFE' -Force

            $result.Status | Should -Be 'Installed'
            $result.Message | Should -BeLike 'Reinstalled*'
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
            Mock -ModuleName PSBar -CommandName Copy-Item -RemoveParameterType 'ToSession' -ParameterFilter {
                $ToSession.ComputerName -eq 'PSBAR-AFD1'
            } -MockWith {
                throw 'There is not enough space on the disk.'
            }

            $results = @(Install-PSBar)

            $results[0].Status | Should -Be 'Installed'
            $results[1].Status | Should -Be 'Failed'
            $results[1].Message | Should -BeLike 'Copying to PSBAR-AFD1 failed*not enough space*'
            Should -Invoke -ModuleName PSBar -CommandName Remove-PSSession -Times 2 -Exactly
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
        }
    }
}
