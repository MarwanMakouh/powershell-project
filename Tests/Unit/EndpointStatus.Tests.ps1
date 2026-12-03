BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

    # What a healthy host reports: the version and schema of this module.
    $moduleVersion = (Import-PowerShellDataFile -Path (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1')).ModuleVersion
    $schemaVersion = (Get-ChildItem -Path (Join-Path -Path $repoRoot -ChildPath 'PSBar\Data\schema') -Filter '*.sql' |
                      ForEach-Object { [int]($_.Name -split '_')[0] } | Measure-Object -Maximum).Maximum
    $locationId = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'

    # The answer of the remote check for one host; -Change overrides fields.
    function New-EndpointAnswer {
        param ([string]$ComputerName, [hashtable]$Change = @{})
        $answer = @{
            PSComputerName    = $ComputerName
            InstalledVersion  = $moduleVersion
            HostRole          = 'Endpoint'
            LocationId        = $locationId
            DatabaseExists    = $true
            SchemaVersion     = $schemaVersion
            EventSourceExists = $true
            Error             = ''
            UtcNow            = [DateTime]::UtcNow.ToString('o')
        }
        foreach ($key in $Change.Keys) { $answer[$key] = $Change[$key] }
        [PSCustomObject]$answer
    }
}

Describe 'Test-PSBarEndpoint' {
    BeforeEach {
        Mock -ModuleName PSBar -CommandName Assert-PSBarHostRole -MockWith { }
        Mock -ModuleName PSBar -CommandName Assert-PSBarPermission -MockWith { }
        Mock -ModuleName PSBar -CommandName Write-PSBarLog -MockWith { }
        Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith {
            @{
                HostRole                  = 'Central'
                ThrottleLimit             = 5
                ClockSkewThresholdSeconds = 120
                Endpoints                 = @(
                    @{ HostName = 'PSBAR-CAFE'; LocationName = 'Cafetaria' }
                    @{ HostName = 'PSBAR-AFD1'; LocationName = 'Afdelingsbar' }
                )
            }
        }
        # The Location row of every host in the central database.
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -MockWith { $locationId }
        # Every host answers as a healthy host, unless a test says otherwise.
        Mock -ModuleName PSBar -CommandName Invoke-Command -MockWith {
            foreach ($computer in $ComputerName) { New-EndpointAnswer -ComputerName $computer }
        }
    }

    It 'refuses without the Manager role' {
        Mock -ModuleName PSBar -CommandName Assert-PSBarPermission -MockWith { throw 'Access denied: this action needs the role Manager.' }

        { Test-PSBarEndpoint } | Should -Throw -ExpectedMessage '*Manager*'
        Should -Invoke -ModuleName PSBar -CommandName Invoke-Command -Times 0 -Exactly
    }

    It 'checks every endpoint of the configuration in one parallel call' {
        $results = @(Test-PSBarEndpoint)

        $results.Count | Should -Be 2
        $results[0].HostName | Should -Be 'PSBAR-CAFE'
        $results[1].HostName | Should -Be 'PSBAR-AFD1'
        Should -Invoke -ModuleName PSBar -CommandName Invoke-Command -Times 1 -Exactly -ParameterFilter {
            (@($ComputerName).Count -eq 2) -and ($ThrottleLimit -eq 5)
        }
    }

    It 'reports a healthy host as Healthy without Issues' {
        $result = Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE'

        $result.PSObject.TypeNames | Should -Contain 'PSBar.EndpointStatus'
        $result.Reachable | Should -BeTrue
        $result.Status | Should -Be 'Healthy'
        @($result.Issues).Count | Should -Be 0
        $result.InstalledVersion | Should -Be $moduleVersion
        $result.ExpectedVersion | Should -Be $moduleVersion
        $result.SchemaVersion | Should -Be $schemaVersion
        [math]::Abs($result.ClockSkewSeconds) | Should -BeLessThan 5
    }

    It 'reports an unreachable host with Reachable false and status Unreachable, and checks the other' {
        Mock -ModuleName PSBar -CommandName Invoke-Command -MockWith {
            New-EndpointAnswer -ComputerName 'PSBAR-CAFE'
            # -ErrorAction Continue: as a real Invoke-Command, a non-terminating error.
            Write-Error -Message '[PSBAR-AFD1] Connecting to remote server PSBAR-AFD1 failed: The WinRM client cannot complete the operation.' `
                        -TargetObject 'PSBAR-AFD1' -ErrorAction Continue
        }

        $results = @(Test-PSBarEndpoint)

        $results[0].Status | Should -Be 'Healthy'
        $results[1].Reachable | Should -BeFalse
        $results[1].Status | Should -Be 'Unreachable'
        $results[1].Issues | Should -BeLike 'Unreachable:*'
        $results[1].InstalledVersion | Should -BeNullOrEmpty
    }

    It 'gives Warning for a version that differs from the central host' {
        Mock -ModuleName PSBar -CommandName Invoke-Command -MockWith {
            New-EndpointAnswer -ComputerName 'PSBAR-CAFE' -Change @{ InstalledVersion = '0.0.1' }
        }

        $result = Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE'

        $result.Status | Should -Be 'Warning'
        $result.InstalledVersion | Should -Be '0.0.1'
        $result.Issues | Should -BeLike "PSBar: version 0.0.1 is installed, the central host has $moduleVersion*"
    }

    It 'gives Warning for a clock difference above the threshold' {
        Mock -ModuleName PSBar -CommandName Invoke-Command -MockWith {
            New-EndpointAnswer -ComputerName 'PSBAR-CAFE' -Change @{ UtcNow = [DateTime]::UtcNow.AddSeconds(300).ToString('o') }
        }

        $result = Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE'

        $result.Status | Should -Be 'Warning'
        $result.ClockSkewSeconds | Should -BeGreaterThan 120
        $result.Issues | Should -BeLike 'Clock:*threshold 120 s*'
    }

    It 'accepts a clock difference below the threshold, also when the host is behind' {
        Mock -ModuleName PSBar -CommandName Invoke-Command -MockWith {
            New-EndpointAnswer -ComputerName 'PSBAR-CAFE' -Change @{ UtcNow = [DateTime]::UtcNow.AddSeconds(-60).ToString('o') }
        }

        $result = Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE'

        $result.Status | Should -Be 'Healthy'
        $result.ClockSkewSeconds | Should -BeLessThan 0
    }

    It 'gives Warning when PSBar is not installed' {
        Mock -ModuleName PSBar -CommandName Invoke-Command -MockWith {
            New-EndpointAnswer -ComputerName 'PSBAR-CAFE' -Change @{ InstalledVersion = $null; HostRole = $null; LocationId = $null; DatabaseExists = $false; SchemaVersion = $null }
        }

        $result = Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE'

        $result.Status | Should -Be 'Warning'
        $result.Issues | Should -BeLike 'PSBar: not installed*'
    }

    It 'gives Warning for a LocationId that differs from the central database' {
        Mock -ModuleName PSBar -CommandName Invoke-Command -MockWith {
            New-EndpointAnswer -ComputerName 'PSBAR-CAFE' -Change @{ LocationId = '00000000-1111-2222-3333-444444444444' }
        }

        $result = Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE'

        $result.Status | Should -Be 'Warning'
        $result.Issues | Should -BeLike "Configuration: LocationId*$locationId*"
    }

    It 'gives Warning for a missing database and a missing event source' {
        Mock -ModuleName PSBar -CommandName Invoke-Command -MockWith {
            New-EndpointAnswer -ComputerName 'PSBAR-CAFE' -Change @{ DatabaseExists = $false; SchemaVersion = $null; EventSourceExists = $false }
        }

        $result = Test-PSBarEndpoint -ComputerName 'PSBAR-CAFE'

        $result.Status | Should -Be 'Warning'
        @($result.Issues).Count | Should -Be 2
        @($result.Issues | Where-Object { $_ -like 'Database:*' }).Count | Should -Be 1
        @($result.Issues | Where-Object { $_ -like 'Event log:*' }).Count | Should -Be 1
    }
}
