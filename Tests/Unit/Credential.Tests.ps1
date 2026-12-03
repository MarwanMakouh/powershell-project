BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

    # A test password, only for these tests.
    $testPassword = 'Test-Only-4711!'
    $testCredential = New-Object -TypeName System.Management.Automation.PSCredential -ArgumentList @(
        'smtp-user', (ConvertTo-SecureString -String $testPassword -AsPlainText -Force))

    # NETWORK SERVICE (S-1-5-20) exists on every Windows computer, also in the CI.
    $serviceSid = 'S-1-5-20'
    $serviceAccount = (New-Object -TypeName System.Security.Principal.SecurityIdentifier -ArgumentList $serviceSid).Translate([System.Security.Principal.NTAccount]).Value

    $savedProgramData = $env:ProgramData
}

AfterAll {
    $env:ProgramData = $savedProgramData
}

Describe 'Save-PSBarCredential and Get-PSBarCredential' {
    BeforeEach {
        # The secrets folder is under $env:ProgramData: a fresh one per test.
        $env:ProgramData = Join-Path -Path $TestDrive -ChildPath ('ProgramData-' + [guid]::NewGuid().ToString('N'))
        $null = New-Item -Path $env:ProgramData -ItemType Directory
        $secretFile = Join-Path -Path $env:ProgramData -ChildPath 'PSBar\secrets\smtp.cred.xml'

        Mock -ModuleName PSBar -CommandName Write-PSBarLog -MockWith { }
        Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith { @{ ServiceAccount = 'BAR\svc-psbar' } }
        # The permissions of the folder are tested separately below.
        Mock -ModuleName PSBar -CommandName Set-PSBarSecretFolderPermission -MockWith { $true }
    }

    It 'stores the credential and reads back the same user name and password' {
        $file = Save-PSBarCredential -Name 'smtp' -Credential $testCredential

        $file.FullName | Should -Be $secretFile
        $read = InModuleScope PSBar { Get-PSBarCredential -Name 'smtp' }
        $read | Should -BeOfType [System.Management.Automation.PSCredential]
        $read.UserName | Should -Be 'smtp-user'
        $read.GetNetworkCredential().Password | Should -BeExactly $testPassword
    }

    It 'does not store the password as readable text' {
        $null = Save-PSBarCredential -Name 'smtp' -Credential $testCredential

        Get-Content -Path $secretFile -Raw | Should -Not -Match ([regex]::Escape($testPassword))
    }

    It 'secures the folder before it writes the file, with the ServiceAccount of the configuration' {
        $null = Save-PSBarCredential -Name 'smtp' -Credential $testCredential

        Should -Invoke -ModuleName PSBar -CommandName Set-PSBarSecretFolderPermission -Times 1 -Exactly -ParameterFilter {
            ($Path -eq (Join-Path -Path $env:ProgramData -ChildPath 'PSBar\secrets')) -and ($ServiceAccount -eq 'BAR\svc-psbar')
        }
    }

    It 'writes nothing when the folder cannot be secured' {
        Mock -ModuleName PSBar -CommandName Set-PSBarSecretFolderPermission -MockWith { throw 'Could not limit the permissions.' }

        { Save-PSBarCredential -Name 'smtp' -Credential $testCredential } | Should -Throw -ExpectedMessage '*Could not limit*'
        Test-Path -Path $secretFile | Should -BeFalse
    }

    It 'replaces an existing credential only with -Force' {
        $null = Save-PSBarCredential -Name 'smtp' -Credential $testCredential
        $other = New-Object -TypeName System.Management.Automation.PSCredential -ArgumentList @(
            'other-user', (ConvertTo-SecureString -String 'Other-Only-4711!' -AsPlainText -Force))

        { Save-PSBarCredential -Name 'smtp' -Credential $other } | Should -Throw -ExpectedMessage "*'smtp' exists already*-Force*"
        (InModuleScope PSBar { Get-PSBarCredential -Name 'smtp' }).UserName | Should -Be 'smtp-user'

        $null = Save-PSBarCredential -Name 'smtp' -Credential $other -Force
        (InModuleScope PSBar { Get-PSBarCredential -Name 'smtp' }).UserName | Should -Be 'other-user'
    }

    It 'writes nothing under -WhatIf' {
        $null = Save-PSBarCredential -Name 'smtp' -Credential $testCredential -WhatIf

        Test-Path -Path $secretFile | Should -BeFalse
    }

    It 'refuses a name that could point outside the secrets folder' {
        { Save-PSBarCredential -Name '..\evil' -Credential $testCredential } | Should -Throw
    }

    It 'gives a clear error when the credential does not exist' {
        { InModuleScope PSBar { Get-PSBarCredential -Name 'missing' } } |
            Should -Throw -ExpectedMessage "*No credential named 'missing'*Save-PSBarCredential*"
    }

    It 'explains that another user stored it when it cannot be decrypted' {
        $null = Save-PSBarCredential -Name 'smtp' -Credential $testCredential
        # What Import-Clixml throws when DPAPI cannot decrypt the password.
        Mock -ModuleName PSBar -CommandName Import-Clixml -MockWith {
            throw (New-Object -TypeName System.Security.Cryptography.CryptographicException -ArgumentList 'Key not valid for use in specified state.')
        }

        { InModuleScope PSBar { Get-PSBarCredential -Name 'smtp' } } |
            Should -Throw -ExpectedMessage '*cannot be read or decrypted*Key not valid*another user or on another computer*-Force*'
    }

    It 'refuses a file that does not hold a credential' {
        $null = New-Item -Path (Split-Path -Path $secretFile -Parent) -ItemType Directory -Force
        'not a credential' | Export-Clixml -Path $secretFile

        { InModuleScope PSBar { Get-PSBarCredential -Name 'smtp' } } | Should -Throw -ExpectedMessage '*does not hold a credential*'
    }
}

Describe 'Set-PSBarSecretFolderPermission' {
    BeforeEach {
        Mock -ModuleName PSBar -CommandName Write-PSBarLog -MockWith { }
        Mock -ModuleName PSBar -CommandName Set-Acl -MockWith { }
        $folder = Join-Path -Path $TestDrive -ChildPath ('secrets-' + [guid]::NewGuid().ToString('N'))
        $null = New-Item -Path $folder -ItemType Directory

        # A protected ACL with exactly the three wanted rules.
        function New-SecretAcl {
            param ([string[]]$Sid)
            $acl = New-Object -TypeName System.Security.AccessControl.DirectorySecurity
            $acl.SetAccessRuleProtection($true, $false)
            foreach ($value in $Sid) {
                $rights = [System.Security.AccessControl.FileSystemRights]::FullControl
                if ($value -eq $serviceSid) { $rights = [System.Security.AccessControl.FileSystemRights]::Modify }
                $acl.AddAccessRule((New-Object -TypeName System.Security.AccessControl.FileSystemAccessRule -ArgumentList @(
                            (New-Object -TypeName System.Security.Principal.SecurityIdentifier -ArgumentList $value), $rights,
                            [System.Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit',
                            [System.Security.AccessControl.PropagationFlags]::None, [System.Security.AccessControl.AccessControlType]::Allow)))
            }
            $acl
        }
    }

    It 'stops inheritance and keeps only SYSTEM, Administrators and the service account' {
        # Not protected, and Users (S-1-5-32-545) may read: as under ProgramData.
        $acl = New-Object -TypeName System.Security.AccessControl.DirectorySecurity
        $acl.AddAccessRule((New-Object -TypeName System.Security.AccessControl.FileSystemAccessRule -ArgumentList @(
                    (New-Object -TypeName System.Security.Principal.SecurityIdentifier -ArgumentList 'S-1-5-32-545'),
                    [System.Security.AccessControl.FileSystemRights]::ReadAndExecute, [System.Security.AccessControl.AccessControlType]::Allow)))
        Mock -ModuleName PSBar -CommandName Get-Acl -MockWith { $acl }

        $changed = InModuleScope PSBar -Parameters @{ Folder = $folder; Account = $serviceAccount } {
            Set-PSBarSecretFolderPermission -Path $Folder -ServiceAccount $Account
        }

        $changed | Should -BeTrue
        Should -Invoke -ModuleName PSBar -CommandName Set-Acl -Times 1 -Exactly -ParameterFilter {
            $sids = @($AclObject.GetAccessRules($true, $true, [System.Security.Principal.SecurityIdentifier]) | ForEach-Object { $_.IdentityReference.Value } | Sort-Object)
            $AclObject.AreAccessRulesProtected -and (($sids -join ',') -eq ((@('S-1-5-18', 'S-1-5-20', 'S-1-5-32-544') | Sort-Object) -join ','))
        }
    }

    It 'changes nothing when the folder is secured already' {
        $acl = New-SecretAcl -Sid 'S-1-5-18', 'S-1-5-32-544', $serviceSid
        Mock -ModuleName PSBar -CommandName Get-Acl -MockWith { $acl }

        $changed = InModuleScope PSBar -Parameters @{ Folder = $folder; Account = $serviceAccount } {
            Set-PSBarSecretFolderPermission -Path $Folder -ServiceAccount $Account
        }

        $changed | Should -BeFalse
        Should -Invoke -ModuleName PSBar -CommandName Set-Acl -Times 0 -Exactly
    }

    It 'adds the service account to a folder that has only SYSTEM and Administrators' {
        $acl = New-SecretAcl -Sid 'S-1-5-18', 'S-1-5-32-544'
        Mock -ModuleName PSBar -CommandName Get-Acl -MockWith { $acl }

        $changed = InModuleScope PSBar -Parameters @{ Folder = $folder; Account = $serviceAccount } {
            Set-PSBarSecretFolderPermission -Path $Folder -ServiceAccount $Account
        }

        $changed | Should -BeTrue
    }

    It 'explains that an administrator is needed when the permissions cannot be set' {
        Mock -ModuleName PSBar -CommandName Get-Acl -MockWith { New-Object -TypeName System.Security.AccessControl.DirectorySecurity }
        Mock -ModuleName PSBar -CommandName Set-Acl -MockWith { throw 'Attempted to perform an unauthorized operation.' }

        {
            InModuleScope PSBar -Parameters @{ Folder = $folder; Account = $serviceAccount } {
                Set-PSBarSecretFolderPermission -Path $Folder -ServiceAccount $Account
            }
        } | Should -Throw -ExpectedMessage '*unauthorized*as administrator*'
    }

    It 'refuses a service account that does not exist' {
        Mock -ModuleName PSBar -CommandName Get-Acl -MockWith { New-Object -TypeName System.Security.AccessControl.DirectorySecurity }

        {
            InModuleScope PSBar -Parameters @{ Folder = $folder } {
                Set-PSBarSecretFolderPermission -Path $Folder -ServiceAccount 'PSBARTEST\does-not-exist-4711'
            }
        } | Should -Throw -ExpectedMessage '*was not found*'
        Should -Invoke -ModuleName PSBar -CommandName Set-Acl -Times 0 -Exactly
    }
}

Describe 'Send-PSBarMail with Mail.CredentialName' {
    BeforeEach {
        Mock -ModuleName PSBar -CommandName Write-PSBarLog -MockWith { }
        Mock -ModuleName PSBar -CommandName Get-PSBarCredential -MockWith { $testCredential }
        # Port 1 on this computer: nothing listens there, so sending fails right away
        # (after the credential was taken).
        Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith {
            @{ Mail = @{ DeliveryMethod = 'Smtp'; SmtpServer = '127.0.0.1'; Port = 1; From = 'psbar@bar.lab'; CredentialName = 'smtp' } }
        }
    }

    It 'logs on with the stored credential of Mail.CredentialName' {
        { InModuleScope PSBar { Send-PSBarMail -To 'manager@bar.lab' -Subject 'Credential test' -HtmlBody '<p>Test</p>' } } | Should -Throw

        Should -Invoke -ModuleName PSBar -CommandName Get-PSBarCredential -Times 1 -Exactly -ParameterFilter { $Name -eq 'smtp' }
    }

    It 'uses -Credential instead of the stored credential when it is given' {
        {
            InModuleScope PSBar -Parameters @{ Credential = $testCredential } {
                Send-PSBarMail -To 'manager@bar.lab' -Subject 'Credential test' -HtmlBody '<p>Test</p>' -Credential $Credential
            }
        } | Should -Throw

        Should -Invoke -ModuleName PSBar -CommandName Get-PSBarCredential -Times 0 -Exactly
    }
}
