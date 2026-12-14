BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

    # An account that exists on every Windows computer, also in the CI:
    # NETWORK SERVICE (SID S-1-5-20). Its name is looked up, because it
    # depends on the language of Windows.
    $serviceSid = 'S-1-5-20'
    $account    = (New-Object -TypeName System.Security.Principal.SecurityIdentifier -ArgumentList $serviceSid).Translate([System.Security.Principal.NTAccount]).Value
    $unknown    = 'PSBARTEST\does-not-exist-4711'

    # An ACL as Get-Acl returns it for a folder; optionally with one rule for the account.
    function New-TestAcl {
        param ([System.Security.AccessControl.FileSystemRights]$Rights)
        $acl = New-Object -TypeName System.Security.AccessControl.DirectorySecurity
        if ($PSBoundParameters.ContainsKey('Rights')) {
            $rule = New-Object -TypeName System.Security.AccessControl.FileSystemAccessRule -ArgumentList @(
                (New-Object -TypeName System.Security.Principal.SecurityIdentifier -ArgumentList $serviceSid), $Rights,
                [System.Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit',
                [System.Security.AccessControl.PropagationFlags]::None, [System.Security.AccessControl.AccessControlType]::Allow)
            $acl.AddAccessRule($rule)
        }
        $acl
    }

    # The local account cmdlets are not loaded in every PowerShell 7 session.
    # Pester can only mock a command that exists, so stubs stand in for them.
    $script:stubs = @()
    if (-not (Get-Command -Name Get-LocalGroupMember -ErrorAction SilentlyContinue)) {
        function global:Get-LocalGroupMember { [CmdletBinding()] param ($SID, $Group) }
        $script:stubs += 'Get-LocalGroupMember'
    }
    if (-not (Get-Command -Name Add-LocalGroupMember -ErrorAction SilentlyContinue)) {
        function global:Add-LocalGroupMember { [CmdletBinding()] param ($SID, $Group, $Member) }
        $script:stubs += 'Add-LocalGroupMember'
    }
}

AfterAll {
    foreach ($name in $script:stubs) { Remove-Item -Path "Function:\$name" -ErrorAction SilentlyContinue }
}

Describe 'Set-PSBarFolderPermission' {
    BeforeEach {
        Mock -ModuleName PSBar -CommandName Write-PSBarLog -MockWith { }
        Mock -ModuleName PSBar -CommandName Set-Acl -MockWith { }
        $folder = Join-Path -Path $TestDrive -ChildPath ('data-' + [guid]::NewGuid().ToString('N'))
        $null = New-Item -Path $folder -ItemType Directory
    }

    It 'gives Modify rights, inherited by subfolders and files, when the account has none' {
        $acl = New-TestAcl
        Mock -ModuleName PSBar -CommandName Get-Acl -MockWith { $acl }

        $result = InModuleScope PSBar -Parameters @{ Folder = $folder; Account = $account } {
            Set-PSBarFolderPermission -Path $Folder -Account $Account
        }

        $result.Change | Should -Be 'Added'
        $result.Target | Should -Be $folder
        Should -Invoke -ModuleName PSBar -CommandName Set-Acl -Times 1 -Exactly -ParameterFilter {
            $rules = @($AclObject.GetAccessRules($true, $false, [System.Security.Principal.SecurityIdentifier]) |
                       Where-Object { $_.IdentityReference.Value -eq 'S-1-5-20' })
            ($LiteralPath -eq $folder) -and ($rules.Count -eq 1) -and
            (($rules[0].FileSystemRights -band [System.Security.AccessControl.FileSystemRights]::Modify) -eq [System.Security.AccessControl.FileSystemRights]::Modify) -and
            ($rules[0].InheritanceFlags -eq [System.Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit') -and
            ($rules[0].AccessControlType -eq 'Allow')
        }
    }

    It 'changes nothing when the account has Modify rights already' {
        $acl = New-TestAcl -Rights Modify
        Mock -ModuleName PSBar -CommandName Get-Acl -MockWith { $acl }

        $result = InModuleScope PSBar -Parameters @{ Folder = $folder; Account = $account } {
            Set-PSBarFolderPermission -Path $Folder -Account $Account
        }

        $result.Change | Should -Be 'Unchanged'
        Should -Invoke -ModuleName PSBar -CommandName Set-Acl -Times 0 -Exactly
    }

    It 'adds Modify when the account only has Read rights' {
        $acl = New-TestAcl -Rights ReadAndExecute
        Mock -ModuleName PSBar -CommandName Get-Acl -MockWith { $acl }

        $result = InModuleScope PSBar -Parameters @{ Folder = $folder; Account = $account } {
            Set-PSBarFolderPermission -Path $Folder -Account $Account
        }

        $result.Change | Should -Be 'Added'
        Should -Invoke -ModuleName PSBar -CommandName Set-Acl -Times 1 -Exactly
    }

    It 'makes a folder that does not exist yet' {
        $acl = New-TestAcl
        Mock -ModuleName PSBar -CommandName Get-Acl -MockWith { $acl }
        $missing = Join-Path -Path $folder -ChildPath 'export'

        $null = InModuleScope PSBar -Parameters @{ Folder = $missing; Account = $account } {
            Set-PSBarFolderPermission -Path $Folder -Account $Account
        }

        Test-Path -Path $missing -PathType Container | Should -BeTrue
        Should -Invoke -ModuleName PSBar -CommandName Set-Acl -Times 1 -Exactly
    }

    It 'refuses an account that does not exist, before changing anything' {
        Mock -ModuleName PSBar -CommandName Get-Acl -MockWith { New-TestAcl }

        {
            InModuleScope PSBar -Parameters @{ Folder = $folder; Account = $unknown } {
                Set-PSBarFolderPermission -Path $Folder -Account $Account
            }
        } | Should -Throw -ExpectedMessage "*'$unknown' was not found*"
        Should -Invoke -ModuleName PSBar -CommandName Get-Acl -Times 0 -Exactly
        Should -Invoke -ModuleName PSBar -CommandName Set-Acl -Times 0 -Exactly
    }

    It 'changes nothing under -WhatIf' {
        Mock -ModuleName PSBar -CommandName Get-Acl -MockWith { New-TestAcl }
        $missing = Join-Path -Path $folder -ChildPath 'logs'

        $null = InModuleScope PSBar -Parameters @{ Folder = $missing; Account = $account } {
            Set-PSBarFolderPermission -Path $Folder -Account $Account -WhatIf
        }

        Test-Path -Path $missing | Should -BeFalse
        Should -Invoke -ModuleName PSBar -CommandName Set-Acl -Times 0 -Exactly
    }
}

Describe 'Add-PSBarRemoteManagementMember' {
    BeforeEach {
        Mock -ModuleName PSBar -CommandName Write-PSBarLog -MockWith { }
        Mock -ModuleName PSBar -CommandName Get-LocalGroupMember -MockWith {
            [PSCustomObject]@{ Name = 'BUILTIN\Administrators'; SID = 'S-1-5-32-544' }
        }
        Mock -ModuleName PSBar -CommandName Add-LocalGroupMember -MockWith { }
    }

    It 'adds the account to the group with the well-known SID S-1-5-32-580' {
        $result = InModuleScope PSBar -Parameters @{ Account = $account } { Add-PSBarRemoteManagementMember -Account $Account }

        $result.Change | Should -Be 'Added'
        Should -Invoke -ModuleName PSBar -CommandName Add-LocalGroupMember -Times 1 -Exactly -ParameterFilter {
            # The real cmdlet turns -Member into LocalPrincipal objects: compare the names.
            $names = @($Member | ForEach-Object { if ($_.PSObject.Properties['Name']) { [string]$_.Name } else { [string]$_ } })
            ([string]$SID -eq 'S-1-5-32-580') -and ($names -contains $account)
        }
        Should -Invoke -ModuleName PSBar -CommandName Get-LocalGroupMember -Times 1 -Exactly -ParameterFilter { [string]$SID -eq 'S-1-5-32-580' }
    }

    It 'changes nothing when the account is a member already (same SID)' {
        Mock -ModuleName PSBar -CommandName Get-LocalGroupMember -MockWith { [PSCustomObject]@{ Name = 'other name'; SID = 'S-1-5-20' } }

        $result = InModuleScope PSBar -Parameters @{ Account = $account } { Add-PSBarRemoteManagementMember -Account $Account }

        $result.Change | Should -Be 'Unchanged'
        Should -Invoke -ModuleName PSBar -CommandName Add-LocalGroupMember -Times 0 -Exactly
    }

    It 'still adds the account when the members cannot be read' {
        Mock -ModuleName PSBar -CommandName Get-LocalGroupMember -MockWith { throw 'Failed to compare two elements in the array.' }

        $result = InModuleScope PSBar -Parameters @{ Account = $account } { Add-PSBarRemoteManagementMember -Account $Account }

        $result.Change | Should -Be 'Added'
        Should -Invoke -ModuleName PSBar -CommandName Add-LocalGroupMember -Times 1 -Exactly
    }

    It 'counts "already a member" as Unchanged' {
        Mock -ModuleName PSBar -CommandName Get-LocalGroupMember -MockWith { throw 'Failed to compare two elements in the array.' }
        Mock -ModuleName PSBar -CommandName Add-LocalGroupMember -MockWith {
            $exception = New-Object -TypeName System.Exception -ArgumentList 'The account is already a member of the group.'
            throw (New-Object -TypeName System.Management.Automation.ErrorRecord -ArgumentList @(
                    $exception, 'MemberExists,Microsoft.PowerShell.Commands.AddLocalGroupMemberCommand',
                    [System.Management.Automation.ErrorCategory]::ResourceExists, $null))
        }

        $result = InModuleScope PSBar -Parameters @{ Account = $account } { Add-PSBarRemoteManagementMember -Account $Account }

        $result.Change | Should -Be 'Unchanged'
    }

    It 'refuses an account that does not exist' {
        { InModuleScope PSBar -Parameters @{ Account = $unknown } { Add-PSBarRemoteManagementMember -Account $Account } } |
            Should -Throw -ExpectedMessage "*'$unknown' was not found*"
        Should -Invoke -ModuleName PSBar -CommandName Add-LocalGroupMember -Times 0 -Exactly
    }

    It 'adds nothing under -WhatIf' {
        $null = InModuleScope PSBar -Parameters @{ Account = $account } { Add-PSBarRemoteManagementMember -Account $Account -WhatIf }

        Should -Invoke -ModuleName PSBar -CommandName Add-LocalGroupMember -Times 0 -Exactly
    }
}

Describe 'Grant-PSBarServiceAccess' {
    BeforeEach {
        Mock -ModuleName PSBar -CommandName Add-PSBarRemoteManagementMember -MockWith {
            [PSCustomObject]@{ Target = 'Remote Management Users'; Account = $Account; Change = 'Added'; Detail = 'S-1-5-32-580' }
        }
        Mock -ModuleName PSBar -CommandName Set-PSBarFolderPermission -MockWith {
            [PSCustomObject]@{ Target = $Path; Account = $Account; Change = 'Unchanged'; Detail = 'Modify' }
        }
    }

    It 'gives remoting and Modify on every folder with -RemoteManagement (a bar location)' {
        $results = @(InModuleScope PSBar {
                Grant-PSBarServiceAccess -Account 'BAR\svc-psbar' -Path 'C:\ProgramData\PSBar\data', 'C:\ProgramData\PSBar\logs' -RemoteManagement
            })

        $results.Count | Should -Be 3
        Should -Invoke -ModuleName PSBar -CommandName Add-PSBarRemoteManagementMember -Times 1 -Exactly -ParameterFilter { $Account -eq 'BAR\svc-psbar' }
        Should -Invoke -ModuleName PSBar -CommandName Set-PSBarFolderPermission -Times 2 -Exactly
        Should -Invoke -ModuleName PSBar -CommandName Set-PSBarFolderPermission -Times 1 -Exactly -ParameterFilter { $Path -eq 'C:\ProgramData\PSBar\logs' }
    }

    It 'gives only folder rights without -RemoteManagement (the central host)' {
        $null = InModuleScope PSBar { Grant-PSBarServiceAccess -Account 'BAR\svc-psbar' -Path 'C:\ProgramData\PSBar\export' }

        Should -Invoke -ModuleName PSBar -CommandName Add-PSBarRemoteManagementMember -Times 0 -Exactly
        Should -Invoke -ModuleName PSBar -CommandName Set-PSBarFolderPermission -Times 1 -Exactly
    }
}

Describe 'Grant-PSBarRoleAccess' {
    BeforeEach {
        # Get-PSBarRoleGroup -Role Teller gives the groups of all three roles; one twice.
        Mock -ModuleName PSBar -CommandName Get-PSBarRoleGroup -MockWith { 'BAR\PSBar-Tellers', 'BAR\PSBar-Managers', 'BAR\PSBar-Admins', 'BAR\PSBar-Tellers' }
        Mock -ModuleName PSBar -CommandName Set-PSBarFolderPermission -MockWith {
            [PSCustomObject]@{ Target = $Path; Account = $Account; Change = 'Added'; Detail = 'Modify' }
        }
    }

    It 'gives every role group Modify on every folder, each group once' {
        $results = @(InModuleScope PSBar { Grant-PSBarRoleAccess -Path 'C:\ProgramData\PSBar\data', 'C:\ProgramData\PSBar\logs' })

        $results.Count | Should -Be 6
        Should -Invoke -ModuleName PSBar -CommandName Get-PSBarRoleGroup -Times 1 -Exactly -ParameterFilter { $Role -eq 'Teller' }
        Should -Invoke -ModuleName PSBar -CommandName Set-PSBarFolderPermission -Times 2 -Exactly -ParameterFilter { $Account -eq 'BAR\PSBar-Tellers' }
        Should -Invoke -ModuleName PSBar -CommandName Set-PSBarFolderPermission -Times 1 -Exactly -ParameterFilter {
            ($Account -eq 'BAR\PSBar-Managers') -and ($Path -eq 'C:\ProgramData\PSBar\logs')
        }
    }

    It 'warns about a group that cannot be found, and still gives the others their rights' {
        Mock -ModuleName PSBar -CommandName Set-PSBarFolderPermission -ParameterFilter { $Account -eq 'BAR\PSBar-Managers' } -MockWith {
            throw "The account 'BAR\PSBar-Managers' was not found."
        }

        $results = @(InModuleScope PSBar { Grant-PSBarRoleAccess -Path 'C:\ProgramData\PSBar\data' -WarningVariable warnings -WarningAction SilentlyContinue; $script:roleWarnings = $warnings })

        $results.Count | Should -Be 2
        @(InModuleScope PSBar { $script:roleWarnings }) | Should -HaveCount 1
    }
}
