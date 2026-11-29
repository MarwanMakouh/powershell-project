BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force
}

Describe 'Test-PSBarPermission' {
    BeforeEach {
        Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith {
            @{
                HostRole = 'Central'
                Roles    = @{
                    Teller  = @('BAR\PSBar-Tellers')
                    Manager = @('BAR\PSBar-Managers')
                    Admin   = @('BAR\PSBar-Admins')
                }
            }
        }
    }

    It 'lets a Teller do Teller actions but not Manager or Admin actions' {
        Mock -ModuleName PSBar -CommandName Get-PSBarIdentityGroup -MockWith { 'BAR\Domain Users', 'BAR\PSBar-Tellers' }
        InModuleScope PSBar {
            Test-PSBarPermission -Role Teller  | Should -BeTrue
            Test-PSBarPermission -Role Manager | Should -BeFalse
            Test-PSBarPermission -Role Admin   | Should -BeFalse
        }
    }

    It 'lets a Manager do Teller and Manager actions but not Admin actions' {
        Mock -ModuleName PSBar -CommandName Get-PSBarIdentityGroup -MockWith { 'BAR\PSBar-Managers' }
        InModuleScope PSBar {
            Test-PSBarPermission -Role Teller  | Should -BeTrue
            Test-PSBarPermission -Role Manager | Should -BeTrue
            Test-PSBarPermission -Role Admin   | Should -BeFalse
        }
    }

    It 'lets an Admin do everything' {
        Mock -ModuleName PSBar -CommandName Get-PSBarIdentityGroup -MockWith { 'BAR\PSBar-Admins' }
        InModuleScope PSBar {
            Test-PSBarPermission -Role Teller  | Should -BeTrue
            Test-PSBarPermission -Role Manager | Should -BeTrue
            Test-PSBarPermission -Role Admin   | Should -BeTrue
        }
    }

    It 'gives no rights without a PSBar group' {
        Mock -ModuleName PSBar -CommandName Get-PSBarIdentityGroup -MockWith { 'BAR\Domain Users', 'BUILTIN\Users' }
        InModuleScope PSBar {
            Test-PSBarPermission -Role Teller  | Should -BeFalse
            Test-PSBarPermission -Role Manager | Should -BeFalse
            Test-PSBarPermission -Role Admin   | Should -BeFalse
        }
    }

    It 'gives no rights when the user has no groups at all' {
        Mock -ModuleName PSBar -CommandName Get-PSBarIdentityGroup -MockWith { }
        InModuleScope PSBar {
            Test-PSBarPermission -Role Teller | Should -BeFalse
        }
    }

    It 'compares group names case-insensitively' {
        Mock -ModuleName PSBar -CommandName Get-PSBarIdentityGroup -MockWith { 'bar\psbar-MANAGERS' }
        InModuleScope PSBar {
            Test-PSBarPermission -Role Manager | Should -BeTrue
            Test-PSBarPermission -Role Teller  | Should -BeTrue
            Test-PSBarPermission -Role Admin   | Should -BeFalse
        }
    }
}

Describe 'Assert-PSBarPermission' {
    BeforeEach {
        Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith {
            @{
                HostRole = 'Central'
                Roles    = @{
                    Teller  = @('BAR\PSBar-Tellers')
                    Manager = @('BAR\PSBar-Managers')
                    Admin   = @('BAR\PSBar-Admins')
                }
            }
        }
        Mock -ModuleName PSBar -CommandName Write-PSBarLog -MockWith { }
        Mock -ModuleName PSBar -CommandName Get-PSBarIdentityGroup -MockWith { 'BAR\PSBar-Tellers' }
    }

    It 'throws an error that names the role and the groups that grant it' {
        InModuleScope PSBar {
            { Assert-PSBarPermission -Role Manager } |
                Should -Throw -ExpectedMessage "*'Manager'*BAR\PSBar-Managers, BAR\PSBar-Admins*"

            $caught = $null
            try { Assert-PSBarPermission -Role Manager } catch { $caught = $_ }
            $caught.FullyQualifiedErrorId | Should -BeLike 'PSBarPermissionDenied*'
            $caught.CategoryInfo.Category | Should -Be 'PermissionDenied'
        }
    }

    It 'logs a refused attempt as Warning' {
        InModuleScope PSBar {
            try { Assert-PSBarPermission -Role Admin } catch { $null = $_ }
        }
        Should -Invoke -ModuleName PSBar -CommandName Write-PSBarLog -Times 1 -Exactly -ParameterFilter {
            ($Level -eq 'Warning') -and ($Message -like "*needs the role 'Admin'*")
        }
    }

    It 'does nothing when the user has the role' {
        InModuleScope PSBar {
            { Assert-PSBarPermission -Role Teller } | Should -Not -Throw
        }
        Should -Invoke -ModuleName PSBar -CommandName Write-PSBarLog -Times 0 -Exactly
    }
}

Describe 'Assert-PSBarHostRole' {
    It 'refuses to run on the wrong host role' {
        Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith { @{ HostRole = 'Endpoint' } }
        InModuleScope PSBar {
            { Assert-PSBarHostRole -HostRole Central -Reason 'The catalog is managed centrally.' } |
                Should -Throw -ExpectedMessage '*catalog is managed centrally*central host*'

            $caught = $null
            try { Assert-PSBarHostRole -HostRole Central } catch { $caught = $_ }
            $caught.FullyQualifiedErrorId | Should -BeLike 'PSBarWrongHostRole*'
        }
    }

    It 'continues on the right host role' {
        Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith { @{ HostRole = 'Central' } }
        InModuleScope PSBar {
            { Assert-PSBarHostRole -HostRole Central } | Should -Not -Throw
        }
    }
}
