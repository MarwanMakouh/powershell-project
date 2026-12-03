BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force
}

Describe 'Test-PSBarPrerequisite' {
    BeforeEach {
        # No real DNS, WinRM or remoting: every host passes unless a test says otherwise.
        Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith { @{ ThrottleLimit = 5 } }
        Mock -ModuleName PSBar -CommandName Write-PSBarLog -MockWith { }
        Mock -ModuleName PSBar -CommandName Resolve-DnsName -MockWith {
            [PSCustomObject]@{ Name = $Name; Type = 'A'; IPAddress = '10.10.10.21' }
        }
        Mock -ModuleName PSBar -CommandName Test-WSMan -MockWith {
            [PSCustomObject]@{ ProductVersion = 'OS: 0.0.0 SP: 0.0 Stack: 3.0' }
        }
        Mock -ModuleName PSBar -CommandName Invoke-Command -MockWith {
            foreach ($computer in $ComputerName) {
                [PSCustomObject]@{
                    PSComputerName   = $computer
                    PSVersion        = '5.1.17763.1'
                    IsAdministrator  = $true
                    UserName         = 'BAR\Administrator'
                    SystemDrive      = 'C:'
                    FreeBytes        = [long]20GB
                    DiskError        = ''
                    InstalledVersion = $null
                }
            }
        }
    }

    It 'reports a host that passes every check as ready' {
        $result = InModuleScope PSBar { Test-PSBarPrerequisite -ComputerName 'PSBAR-CAFE' }

        $result.PSObject.TypeNames | Should -Contain 'PSBar.PrerequisiteResult'
        $result.HostName | Should -Be 'PSBAR-CAFE'
        $result.Ready | Should -BeTrue
        $result.PSVersion | Should -Be '5.1.17763.1'
        $result.InstalledVersion | Should -BeNullOrEmpty
        @($result.Problems).Count | Should -Be 0
    }

    It 'returns one object per host, in the order given, without duplicates' {
        $results = @(InModuleScope PSBar { Test-PSBarPrerequisite -ComputerName 'PSBAR-CAFE', 'PSBAR-AFD1', 'psbar-cafe' })

        $results.Count | Should -Be 2
        $results[0].HostName | Should -Be 'PSBAR-CAFE'
        $results[1].HostName | Should -Be 'PSBAR-AFD1'
        Should -Invoke -ModuleName PSBar -CommandName Invoke-Command -Times 1 -Exactly
    }

    It 'reports the PSBar version that is already installed' {
        Mock -ModuleName PSBar -CommandName Invoke-Command -MockWith {
            [PSCustomObject]@{
                PSComputerName = 'PSBAR-CAFE'; PSVersion = '5.1.17763.1'; IsAdministrator = $true; UserName = 'BAR\Administrator'
                SystemDrive = 'C:'; FreeBytes = [long]20GB; DiskError = ''; InstalledVersion = '0.2.0'
            }
        }

        $result = InModuleScope PSBar { Test-PSBarPrerequisite -ComputerName 'PSBAR-CAFE' }

        $result.InstalledVersion | Should -Be '0.2.0'
        $result.Ready | Should -BeTrue
    }

    It 'reports a name that does not resolve and does not contact that host' {
        Mock -ModuleName PSBar -CommandName Resolve-DnsName -ParameterFilter { $Name -eq 'PSBAR-GHOST' } -MockWith {
            throw 'PSBAR-GHOST : DNS name does not exist'
        }

        $results = @(InModuleScope PSBar { Test-PSBarPrerequisite -ComputerName 'PSBAR-GHOST', 'PSBAR-CAFE' })

        $results[0].Ready | Should -BeFalse
        $results[0].Problems | Should -BeLike 'DNS:*'
        $results[1].Ready | Should -BeTrue
        Should -Invoke -ModuleName PSBar -CommandName Test-WSMan -Times 0 -Exactly -ParameterFilter { $ComputerName -eq 'PSBAR-GHOST' }
        Should -Invoke -ModuleName PSBar -CommandName Invoke-Command -Times 1 -Exactly -ParameterFilter {
            (@($ComputerName) -notcontains 'PSBAR-GHOST') -and (@($ComputerName) -contains 'PSBAR-CAFE')
        }
    }

    It 'reports a host without WinRM and does not run the remote checks there' {
        Mock -ModuleName PSBar -CommandName Test-WSMan -ParameterFilter { $ComputerName -eq 'PSBAR-AFD1' } -MockWith {
            throw 'The WinRM client cannot complete the operation within the time specified.'
        }

        $results = @(InModuleScope PSBar { Test-PSBarPrerequisite -ComputerName 'PSBAR-CAFE', 'PSBAR-AFD1' })

        $results[0].Ready | Should -BeTrue
        $results[1].Ready | Should -BeFalse
        $results[1].Problems | Should -BeLike 'WinRM:*'
        Should -Invoke -ModuleName PSBar -CommandName Invoke-Command -Times 1 -Exactly -ParameterFilter {
            @($ComputerName) -notcontains 'PSBAR-AFD1'
        }
    }

    It 'reports a PowerShell version older than 5.1' {
        Mock -ModuleName PSBar -CommandName Invoke-Command -MockWith {
            [PSCustomObject]@{
                PSComputerName = 'PSBAR-CAFE'; PSVersion = '4.0'; IsAdministrator = $true; UserName = 'BAR\Administrator'
                SystemDrive = 'C:'; FreeBytes = [long]20GB; DiskError = ''; InstalledVersion = $null
            }
        }

        $result = InModuleScope PSBar { Test-PSBarPrerequisite -ComputerName 'PSBAR-CAFE' }

        $result.Ready | Should -BeFalse
        $result.PSVersion | Should -Be '4.0'
        $result.Problems | Should -BeLike '*at least 5.1*'
    }

    It 'reports a session without administrator rights' {
        Mock -ModuleName PSBar -CommandName Invoke-Command -MockWith {
            [PSCustomObject]@{
                PSComputerName = 'PSBAR-CAFE'; PSVersion = '5.1.17763.1'; IsAdministrator = $false; UserName = 'BAR\test.teller'
                SystemDrive = 'C:'; FreeBytes = [long]20GB; DiskError = ''; InstalledVersion = $null
            }
        }

        $result = InModuleScope PSBar { Test-PSBarPrerequisite -ComputerName 'PSBAR-CAFE' }

        $result.Ready | Should -BeFalse
        $result.Problems | Should -BeLike '*BAR\test.teller*no administrator rights*'
    }

    It 'reports less than 200 MB free on the system drive' {
        Mock -ModuleName PSBar -CommandName Invoke-Command -MockWith {
            [PSCustomObject]@{
                PSComputerName = 'PSBAR-CAFE'; PSVersion = '5.1.17763.1'; IsAdministrator = $true; UserName = 'BAR\Administrator'
                SystemDrive = 'C:'; FreeBytes = [long]150MB; DiskError = ''; InstalledVersion = $null
            }
        }

        $result = InModuleScope PSBar { Test-PSBarPrerequisite -ComputerName 'PSBAR-CAFE' }

        $result.Ready | Should -BeFalse
        $result.Problems | Should -BeLike '*only 150 MB free*at least 200 MB*'
    }

    It 'lists every problem of a host, not only the first one' {
        Mock -ModuleName PSBar -CommandName Invoke-Command -MockWith {
            [PSCustomObject]@{
                PSComputerName = 'PSBAR-CAFE'; PSVersion = '3.0'; IsAdministrator = $false; UserName = 'BAR\test.teller'
                SystemDrive = 'C:'; FreeBytes = [long]10MB; DiskError = ''; InstalledVersion = $null
            }
        }

        $result = InModuleScope PSBar { Test-PSBarPrerequisite -ComputerName 'PSBAR-CAFE' }

        @($result.Problems).Count | Should -Be 3
    }

    It 'keeps checking the other hosts when one host fails during remoting' {
        Mock -ModuleName PSBar -CommandName Invoke-Command -MockWith {
            [PSCustomObject]@{
                PSComputerName = 'PSBAR-CAFE'; PSVersion = '5.1.17763.1'; IsAdministrator = $true; UserName = 'BAR\Administrator'
                SystemDrive = 'C:'; FreeBytes = [long]20GB; DiskError = ''; InstalledVersion = $null
            }
            # -ErrorAction Continue: a real Invoke-Command writes a non-terminating
            # error for the failing host; inside a Pester mock Write-Error would
            # otherwise follow the preference of the test and stop the mock.
            Write-Error -Message '[PSBAR-AFD1] Connecting to remote server PSBAR-AFD1 failed: Access is denied.' -TargetObject 'PSBAR-AFD1' -ErrorAction Continue
        }

        $results = @(InModuleScope PSBar { Test-PSBarPrerequisite -ComputerName 'PSBAR-CAFE', 'PSBAR-AFD1' })

        $results.Count | Should -Be 2
        $results[0].Ready | Should -BeTrue
        $results[1].Ready | Should -BeFalse
        $results[1].Problems | Should -BeLike 'Remoting:*PSBAR-AFD1*'
    }

    It 'uses ThrottleLimit from the configuration by default' {
        Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith { @{ ThrottleLimit = 7 } }

        $null = InModuleScope PSBar { Test-PSBarPrerequisite -ComputerName 'PSBAR-CAFE' }

        Should -Invoke -ModuleName PSBar -CommandName Invoke-Command -Times 1 -Exactly -ParameterFilter { $ThrottleLimit -eq 7 }
    }

    It 'uses 5 when there is no configuration' {
        Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith { throw 'No PSBar configuration file found.' }

        $null = InModuleScope PSBar { Test-PSBarPrerequisite -ComputerName 'PSBAR-CAFE' }

        Should -Invoke -ModuleName PSBar -CommandName Invoke-Command -Times 1 -Exactly -ParameterFilter { $ThrottleLimit -eq 5 }
    }

    It 'passes a given ThrottleLimit and Credential to Invoke-Command' {
        # An empty SecureString: a test never needs a real password.
        $credential = New-Object -TypeName System.Management.Automation.PSCredential -ArgumentList 'BAR\Administrator', (New-Object -TypeName System.Security.SecureString)

        $null = InModuleScope PSBar -Parameters @{ Credential = $credential } {
            Test-PSBarPrerequisite -ComputerName 'PSBAR-CAFE' -ThrottleLimit 2 -Credential $Credential
        }

        Should -Invoke -ModuleName PSBar -CommandName Invoke-Command -Times 1 -Exactly -ParameterFilter {
            ($ThrottleLimit -eq 2) -and ($Credential.UserName -eq 'BAR\Administrator')
        }
        Should -Invoke -ModuleName PSBar -CommandName Get-PSBarConfig -Times 0 -Exactly
    }
}
