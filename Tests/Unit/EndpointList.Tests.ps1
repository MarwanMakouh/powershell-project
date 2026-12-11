BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

    $groupDn = 'CN=PSBar-Endpoints,OU=Groups,OU=PSBar,DC=bar,DC=lab'

    # A configuration with both sources filled in; a test picks one.
    function New-TestConfig {
        param ([string]$Source = 'Config', [string]$Group = 'PSBar-Endpoints')
        @{
            HostRole       = 'Central'
            ThrottleLimit  = 5
            EndpointSource = $Source
            EndpointGroup  = $Group
            Endpoints      = @(@{ HostName = 'PSBAR-CAFE'; LocationName = 'Cafetaria' }, @{ HostName = 'PSBAR-AFD1'; LocationName = 'Afdelingsbar' })
        }
    }
}

Describe 'Get-PSBarEndpointList' {
    BeforeEach {
        # The domain: the group, and its computers (unsorted, one without description).
        Mock -ModuleName PSBar -CommandName Find-PSBarDirectoryEntry -ParameterFilter { $Filter -like '*(objectCategory=group)*' } -MockWith {
            [PSCustomObject]@{ distinguishedName = $groupDn }
        }
        Mock -ModuleName PSBar -CommandName Find-PSBarDirectoryEntry -ParameterFilter { $Filter -like '*(objectCategory=computer)*' } -MockWith {
            [PSCustomObject]@{ name = 'PSBAR-CAFE'; description = 'Cafetaria' }
            [PSCustomObject]@{ name = 'PSBAR-AFD1'; description = 'Afdeling 1' }
            [PSCustomObject]@{ name = 'PSBAR-AFD2'; description = $null }
        }
    }

    Context 'EndpointSource Config' {
        It 'returns Endpoints of the configuration, in their order, without searching AD' {
            $list = @(InModuleScope PSBar -Parameters @{ Config = (New-TestConfig) } { param ($Config) Get-PSBarEndpointList -Config $Config })

            $list.Count | Should -Be 2
            $list[0].PSObject.TypeNames | Should -Contain 'PSBar.Endpoint'
            ($list | ForEach-Object { "$($_.HostName)|$($_.LocationName)|$($_.Source)" }) | Should -Be @('PSBAR-CAFE|Cafetaria|Config', 'PSBAR-AFD1|Afdelingsbar|Config')
            Should -Invoke -ModuleName PSBar -CommandName Find-PSBarDirectoryEntry -Times 0 -Exactly
        }

        It 'uses Config for an older configuration without EndpointSource' {
            $config = New-TestConfig
            $config.Remove('EndpointSource')
            $config.Remove('EndpointGroup')

            $list = @(InModuleScope PSBar -Parameters @{ Config = $config } { param ($Config) Get-PSBarEndpointList -Config $Config })

            $list.Count | Should -Be 2
            $list[0].Source | Should -Be 'Config'
        }
    }

    Context 'EndpointSource ADGroup' {
        It 'returns the computers of the group, sorted, with the description as LocationName' {
            $list = @(InModuleScope PSBar -Parameters @{ Config = (New-TestConfig -Source ADGroup) } { param ($Config) Get-PSBarEndpointList -Config $Config })

            ($list | ForEach-Object { "$($_.HostName)|$($_.LocationName)|$($_.Source)" }) | Should -Be @(
                'PSBAR-AFD1|Afdeling 1|ADGroup'
                'PSBAR-AFD2|PSBAR-AFD2|ADGroup'
                'PSBAR-CAFE|Cafetaria|ADGroup'
            )
        }

        It 'searches the group by its name, and its computers also through nested groups' {
            $null = InModuleScope PSBar -Parameters @{ Config = (New-TestConfig -Source ADGroup) } { param ($Config) Get-PSBarEndpointList -Config $Config }

            Should -Invoke -ModuleName PSBar -CommandName Find-PSBarDirectoryEntry -Times 1 -Exactly -ParameterFilter {
                $Filter -eq '(&(objectCategory=group)(sAMAccountName=PSBar-Endpoints))'
            }
            Should -Invoke -ModuleName PSBar -CommandName Find-PSBarDirectoryEntry -Times 1 -Exactly -ParameterFilter {
                ($Filter -eq "(&(objectCategory=computer)(memberOf:1.2.840.113556.1.4.1941:=$groupDn))") -and ((@($Property) -join ',') -eq 'name,description')
            }
        }

        It 'escapes the characters of an LDAP filter in the distinguished name of the group' {
            Mock -ModuleName PSBar -CommandName Find-PSBarDirectoryEntry -ParameterFilter { $Filter -like '*(objectCategory=group)*' } -MockWith {
                [PSCustomObject]@{ distinguishedName = 'CN=PSBar (bar*),OU=Groups,DC=bar,DC=lab' }
            }

            $null = InModuleScope PSBar -Parameters @{ Config = (New-TestConfig -Source ADGroup) } { param ($Config) Get-PSBarEndpointList -Config $Config }

            Should -Invoke -ModuleName PSBar -CommandName Find-PSBarDirectoryEntry -Times 1 -Exactly -ParameterFilter {
                $Filter -eq '(&(objectCategory=computer)(memberOf:1.2.840.113556.1.4.1941:=CN=PSBar \28bar\2a\29,OU=Groups,DC=bar,DC=lab))'
            }
        }

        It 'refuses a group name that does not fit in an LDAP filter, without searching' {
            { InModuleScope PSBar -Parameters @{ Config = (New-TestConfig -Source ADGroup -Group 'x)(cn=*') } { param ($Config) Get-PSBarEndpointList -Config $Config } } |
                Should -Throw -ExpectedMessage '*not a valid name*'
            Should -Invoke -ModuleName PSBar -CommandName Find-PSBarDirectoryEntry -Times 0 -Exactly
        }

        It 'stops with a clear error when the group does not exist' {
            Mock -ModuleName PSBar -CommandName Find-PSBarDirectoryEntry -ParameterFilter { $Filter -like '*(objectCategory=group)*' } -MockWith { }

            { InModuleScope PSBar -Parameters @{ Config = (New-TestConfig -Source ADGroup) } { param ($Config) Get-PSBarEndpointList -Config $Config } } |
                Should -Throw -ExpectedMessage "*AD group 'PSBar-Endpoints'*not found*"
        }

        It 'warns when the group has no computers' {
            Mock -ModuleName PSBar -CommandName Find-PSBarDirectoryEntry -ParameterFilter { $Filter -like '*(objectCategory=computer)*' } -MockWith { }

            $list = @(InModuleScope PSBar -Parameters @{ Config = (New-TestConfig -Source ADGroup) } {
                    param ($Config)
                    Get-PSBarEndpointList -Config $Config -WarningVariable warnings -WarningAction SilentlyContinue
                    $script:warnings = $warnings
                })

            $list.Count | Should -Be 0
            InModuleScope PSBar { $script:warnings } | Should -BeLike '*has no computers*'
        }

        It 'gives the cmdlets the bar locations of the group, such as Test-PSBarConfiguration' {
            Mock -ModuleName PSBar -CommandName Assert-PSBarHostRole -MockWith { }
            Mock -ModuleName PSBar -CommandName Assert-PSBarPermission -MockWith { }
            Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith { New-TestConfig -Source ADGroup }
            Mock -ModuleName PSBar -CommandName Get-PSBarDrift -MockWith { }

            $null = Test-PSBarConfiguration

            Should -Invoke -ModuleName PSBar -CommandName Get-PSBarDrift -Times 1 -Exactly -ParameterFilter { (@($HostName) -join ',') -eq 'PSBAR-AFD1,PSBAR-AFD2,PSBAR-CAFE' }
        }

        It 'gives the desired state the LocationName of the description' {
            Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -like '*FROM Location WHERE HostName*' } -MockWith { 'cd047a3d-0c32-4368-9d3f-521c603ebb83' }
            $central = Import-PowerShellDataFile -Path (Join-Path -Path $repoRoot -ChildPath 'Config\PSBar.config.example.psd1')
            $central.EndpointSource = 'ADGroup'

            $desired = InModuleScope PSBar -Parameters @{ Central = $central } { param ($Central) Get-PSBarDesiredState -HostName 'PSBAR-AFD1' -CentralConfig $Central }

            $desired.LocationName | Should -Be 'Afdeling 1'
            $desired.ConfigurationText | Should -Match "LocationName\s+= 'Afdeling 1'"
        }
    }
}

Describe 'Test-PSBarConfig: EndpointSource and EndpointGroup' {
    BeforeAll {
        $example = Import-PowerShellDataFile -Path (Join-Path -Path $repoRoot -ChildPath 'Config\PSBar.config.example.psd1')
    }

    It 'accepts Config and ADGroup with a group name' {
        foreach ($source in 'Config', 'ADGroup') {
            $config = $example.Clone()
            $config.EndpointSource = $source
            $config.EndpointGroup = 'PSBar-Endpoints'
            { InModuleScope PSBar -Parameters @{ Config = $config } { param ($Config) Test-PSBarConfig -Config $Config -ErrorAction Stop } } | Should -Not -Throw
        }
    }

    It 'rejects another EndpointSource' {
        $config = $example.Clone()
        $config.EndpointSource = 'LDAP'

        { InModuleScope PSBar -Parameters @{ Config = $config } { param ($Config) Test-PSBarConfig -Config $Config -ErrorAction Stop } } |
            Should -Throw -ExpectedMessage "*'EndpointSource' must be 'Config' or 'ADGroup'*"
    }

    It 'rejects an EndpointGroup with characters of an LDAP filter, or with a domain' {
        foreach ($group in 'PSBar*', 'x)(cn=*', 'BAR\PSBar-Endpoints', '') {
            $config = $example.Clone()
            $config.EndpointGroup = $group
            { InModuleScope PSBar -Parameters @{ Config = $config } { param ($Config) Test-PSBarConfig -Config $Config -ErrorAction Stop } } |
                Should -Throw -ExpectedMessage "*'EndpointGroup' must be the name of an AD group*" -Because "'$group' is not a group name"
        }
    }

    It 'gives an older file without the keys the defaults Config and PSBar-Endpoints' {
        $defaults = InModuleScope PSBar { Get-PSBarConfigDefault }

        $defaults.EndpointSource | Should -Be 'Config'
        $defaults.EndpointGroup | Should -Be 'PSBar-Endpoints'
    }
}
