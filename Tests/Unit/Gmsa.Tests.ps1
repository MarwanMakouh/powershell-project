BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

    $moduleVersion     = (Import-PowerShellDataFile -Path (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1')).ModuleVersion
    $savedProgramData  = $env:ProgramData
    $savedProgramFiles = $env:ProgramFiles

    # The gMSA of the lab. It only exists in bar.lab, so every test replaces the
    # lookup of its SID (Get-PSBarAccountSid) with a mock.
    $gmsa    = 'BAR\gmsa-psbar$'
    $gmsaSid = 'S-1-5-21-1111111111-2222222222-3333333333-1105'

    # A test password, only for these tests.
    $serviceCredential = New-Object -TypeName System.Management.Automation.PSCredential -ArgumentList @(
        'BAR\svc-psbar', (ConvertTo-SecureString -String 'Test-Only-4711!' -AsPlainText -Force))
    $gmsaCredential = New-Object -TypeName System.Management.Automation.PSCredential -ArgumentList @(
        $gmsa, (ConvertTo-SecureString -String 'Test-Only-4711!' -AsPlainText -Force))

    # The local account cmdlets are not loaded in every PowerShell 7 session,
    # and Test-ADServiceAccount needs RSAT. Pester can only mock a command that
    # exists, so stubs stand in for them.
    $script:stubs = @()
    if (-not (Get-Command -Name Get-LocalGroupMember -ErrorAction SilentlyContinue)) {
        function global:Get-LocalGroupMember { [CmdletBinding()] param ($SID, $Group) }
        $script:stubs += 'Get-LocalGroupMember'
    }
    if (-not (Get-Command -Name Add-LocalGroupMember -ErrorAction SilentlyContinue)) {
        function global:Add-LocalGroupMember { [CmdletBinding()] param ($SID, $Group, $Member) }
        $script:stubs += 'Add-LocalGroupMember'
    }
    if (-not (Get-Command -Name Test-ADServiceAccount -ErrorAction SilentlyContinue)) {
        function global:Test-ADServiceAccount { [CmdletBinding()] param ($Identity) }
        $script:stubs += 'Test-ADServiceAccount'
    }
}

AfterAll {
    $env:ProgramData  = $savedProgramData
    $env:ProgramFiles = $savedProgramFiles
    foreach ($name in $script:stubs) { Remove-Item -Path "Function:\$name" -ErrorAction SilentlyContinue }
}

Describe 'Test-PSBarGmsaAccount' {
    It 'returns <Expected> for <Account>' -ForEach @(
        @{ Account = 'BAR\gmsa-psbar$'; Expected = $true }
        @{ Account = 'gmsa-psbar$'; Expected = $true }
        @{ Account = ' BAR\gmsa-psbar$ '; Expected = $true }
        @{ Account = 'BAR\svc-psbar'; Expected = $false }
        @{ Account = 'BAR\gmsa-psbar'; Expected = $false }
        @{ Account = 'BAR\$'; Expected = $false }
        @{ Account = ''; Expected = $false }
    ) {
        InModuleScope PSBar -Parameters @{ Account = $Account } { Test-PSBarGmsaAccount -Account $Account } | Should -Be $Expected
    }
}

Describe 'Register-PSBarTask -Type DailyRun with a gMSA' {
    BeforeEach {
        $root = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
        $env:ProgramData  = Join-Path -Path $root -ChildPath 'ProgramData'
        $env:ProgramFiles = Join-Path -Path $root -ChildPath 'ProgramFiles'
        $installed = Join-Path -Path $env:ProgramFiles -ChildPath "WindowsPowerShell\Modules\PSBar\$moduleVersion"
        $null = New-Item -Path $installed -ItemType Directory -Force
        Set-Content -Path (Join-Path -Path $installed -ChildPath 'PSBar.psd1') -Value '@{}'
        $scriptPath = Join-Path -Path $env:ProgramData -ChildPath 'PSBar\bin\Invoke-PSBarTask.ps1'
        $powershell = Join-Path -Path $env:SystemRoot -ChildPath 'System32\WindowsPowerShell\v1.0\powershell.exe'

        Mock -ModuleName PSBar -CommandName Test-PSBarAdministrator -MockWith { $true }
        Mock -ModuleName PSBar -CommandName Assert-PSBarPermission -MockWith { }
        Mock -ModuleName PSBar -CommandName Assert-PSBarHostRole -MockWith { }
        Mock -ModuleName PSBar -CommandName Write-PSBarLog -MockWith { }
        Mock -ModuleName PSBar -CommandName Set-PSBarProtectedFolder -MockWith { $true }
        Mock -ModuleName PSBar -CommandName Get-ExecutionPolicy -MockWith { 'RemoteSigned' }
        Mock -ModuleName PSBar -CommandName Grant-PSBarBatchLogonRight -MockWith {
            [PSCustomObject]@{ Target = 'SeBatchLogonRight'; Account = $Account; Change = 'Added'; Detail = $gmsaSid }
        }
        Mock -ModuleName PSBar -CommandName Grant-PSBarServiceAccess -MockWith {
            foreach ($folder in $Path) { [PSCustomObject]@{ Target = $folder; Account = $Account; Change = 'Added'; Detail = 'Modify' } }
        }
        Mock -ModuleName PSBar -CommandName Set-PSBarSecretFolderPermission -MockWith { $true }
        # A hashtable, so a test can change the account that the mock returns.
        $config = @{ HostRole = 'Central'; ServiceAccount = $gmsa; ScheduleTime = '02:30'
                     DataPath = 'C:\ProgramData\PSBar\data'; LogPath = 'C:\ProgramData\PSBar\logs'; ExportPath = 'C:\ProgramData\PSBar\export' }
        Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith { $config.Clone() }

        Mock -ModuleName PSBar -CommandName Get-ScheduledTask -MockWith { }
        Mock -ModuleName PSBar -CommandName New-ScheduledTaskAction -MockWith { [PSCustomObject]@{ Execute = $Execute; Argument = $Argument } }
        Mock -ModuleName PSBar -CommandName New-ScheduledTaskTrigger -MockWith { [PSCustomObject]@{ Daily = [bool]$Daily; At = $At } }
        Mock -ModuleName PSBar -CommandName New-ScheduledTaskSettingsSet -MockWith { [PSCustomObject]@{ ExecutionTimeLimit = $ExecutionTimeLimit } }
        Mock -ModuleName PSBar -CommandName New-ScheduledTaskPrincipal -MockWith { [PSCustomObject]@{ UserId = $UserId; LogonType = $LogonType; RunLevel = $RunLevel } }
        Mock -ModuleName PSBar -CommandName Register-ScheduledTask -RemoveParameterType 'Action', 'Trigger', 'Settings', 'Principal' -MockWith { }

        # A task as Get-ScheduledTask returns it, for the given account.
        function New-ExistingTask {
            param ([string]$UserId)
            [PSCustomObject]@{
                TaskPath  = '\PSBar\'
                TaskName  = 'PSBar DailyRun'
                Actions   = @([PSCustomObject]@{ Execute = $powershell; Arguments = "-NoProfile -NonInteractive -File `"$scriptPath`" -Type DailyRun" })
                Triggers  = @([PSCustomObject]@{ StartBoundary = '2026-12-01T02:30:00'; DaysInterval = 1 })
                Principal = [PSCustomObject]@{ UserId = $UserId; LogonType = 'Password'; RunLevel = 'Limited' }
                Settings  = [PSCustomObject]@{ ExecutionTimeLimit = 'PT2H' }
            }
        }
    }

    It 'registers the task with a principal for the gMSA, LogonType Password, without a password or -Credential' {
        $result = Register-PSBarTask -Type DailyRun

        $result.Status | Should -Be 'Created'
        $result.Account | Should -Be $gmsa
        Should -Invoke -ModuleName PSBar -CommandName New-ScheduledTaskPrincipal -Times 1 -Exactly -ParameterFilter {
            ($UserId -eq $gmsa) -and ($LogonType -eq 'Password') -and ($RunLevel -eq 'Limited')
        }
        Should -Invoke -ModuleName PSBar -CommandName Register-ScheduledTask -Times 1 -Exactly -ParameterFilter {
            ($TaskName -eq 'PSBar DailyRun') -and ($null -ne $Principal) -and ($Principal.UserId -eq $gmsa) -and
            [string]::IsNullOrEmpty($User) -and [string]::IsNullOrEmpty($Password)
        }
    }

    It 'gives the gMSA the right to log on as a batch job, with the existing function' {
        $result = Register-PSBarTask -Type DailyRun

        $result.BatchLogonRight | Should -Be 'Added'
        Should -Invoke -ModuleName PSBar -CommandName Grant-PSBarBatchLogonRight -Times 1 -Exactly -ParameterFilter { $Account -eq $gmsa }
    }

    It 'gives the gMSA Modify on the folders of the nightly run on this host, and the secrets folder when it exists' {
        $secrets = Join-Path -Path $env:ProgramData -ChildPath 'PSBar\secrets'
        $null = New-Item -Path $secrets -ItemType Directory -Force

        $result = Register-PSBarTask -Type DailyRun

        $result.ServiceAccess | Should -Be '4 right(s) added, 0 already in place'
        Should -Invoke -ModuleName PSBar -CommandName Grant-PSBarServiceAccess -Times 1 -Exactly -ParameterFilter {
            ($Account -eq $gmsa) -and ($Path -contains 'C:\ProgramData\PSBar\data') -and ($Path -contains 'C:\ProgramData\PSBar\export') -and
            ($Path -contains (Join-Path -Path $env:ProgramData -ChildPath 'PSBar\runs')) -and -not $RemoteManagement
        }
        Should -Invoke -ModuleName PSBar -CommandName Set-PSBarSecretFolderPermission -Times 1 -Exactly -ParameterFilter {
            ($Path -eq $secrets) -and ($ServiceAccount -eq $gmsa)
        }
    }

    It 'warns that -Credential is ignored for a gMSA, and still uses no password' {
        $result = Register-PSBarTask -Type DailyRun -Credential $gmsaCredential -WarningVariable warnings -WarningAction SilentlyContinue

        $result.Status | Should -Be 'Created'
        @($warnings | Where-Object { "$_" -like '*-Credential is ignored*gMSA*' }).Count | Should -Be 1
        Should -Invoke -ModuleName PSBar -CommandName Register-ScheduledTask -Times 1 -Exactly -ParameterFilter {
            ($null -ne $Principal) -and [string]::IsNullOrEmpty($Password)
        }
    }

    It 'does not warn without -Credential' {
        $null = Register-PSBarTask -Type DailyRun -WarningVariable warnings -WarningAction SilentlyContinue

        @($warnings).Count | Should -Be 0
    }

    It 'leaves a task that already runs as the gMSA alone' {
        $null = Register-PSBarTask -Type DailyRun
        Mock -ModuleName PSBar -CommandName Get-ScheduledTask -MockWith { New-ExistingTask -UserId 'gmsa-psbar$' }

        (Register-PSBarTask -Type DailyRun).Status | Should -Be 'Unchanged'
        Should -Invoke -ModuleName PSBar -CommandName Register-ScheduledTask -Times 1 -Exactly
    }

    It 'switches a task of svc-psbar to the gMSA without -Credential' {
        $null = Register-PSBarTask -Type DailyRun
        Mock -ModuleName PSBar -CommandName Get-ScheduledTask -MockWith { New-ExistingTask -UserId 'BAR\svc-psbar' }

        (Register-PSBarTask -Type DailyRun).Status | Should -Be 'Updated'
    }

    It 'still needs -Credential to switch back to a user account, and then uses the password' {
        $config.ServiceAccount = 'BAR\svc-psbar'
        Mock -ModuleName PSBar -CommandName Get-ScheduledTask -MockWith { New-ExistingTask -UserId 'gmsa-psbar$' }

        { Register-PSBarTask -Type DailyRun } | Should -Throw -ExpectedMessage '*-Credential for BAR\svc-psbar*'

        (Register-PSBarTask -Type DailyRun -Credential $serviceCredential).Status | Should -Be 'Updated'
        Should -Invoke -ModuleName PSBar -CommandName Register-ScheduledTask -Times 1 -Exactly -ParameterFilter {
            ($User -eq 'BAR\svc-psbar') -and ($Password -eq 'Test-Only-4711!') -and ($null -eq $Principal)
        }
        Should -Invoke -ModuleName PSBar -CommandName New-ScheduledTaskPrincipal -Times 0 -Exactly
    }
}

Describe 'Set-PSBarConfig -ServiceAccount' {
    BeforeEach {
        $file = Join-Path -Path $TestDrive -ChildPath ('PSBar.config.' + [guid]::NewGuid().ToString('N') + '.psd1')
        Copy-Item -Path (Join-Path -Path $repoRoot -ChildPath 'Config\PSBar.config.example.psd1') -Destination $file
    }

    It 'switches to the gMSA and back, without touching Mail' {
        $before = Import-PowerShellDataFile -Path $file

        Set-PSBarConfig -Path $file -ServiceAccount $gmsa
        $afterGmsa = Import-PowerShellDataFile -Path $file
        Set-PSBarConfig -Path $file -ServiceAccount 'BAR\svc-psbar'
        $afterUser = Import-PowerShellDataFile -Path $file

        $afterGmsa.ServiceAccount | Should -Be $gmsa
        $afterUser.ServiceAccount | Should -Be 'BAR\svc-psbar'
        $afterUser.Mail.From | Should -Be $before.Mail.From
        $afterUser.Mail.SmtpServer | Should -Be $before.Mail.SmtpServer
        Test-Path -Path "$file.bak" | Should -BeTrue
    }

    It 'refuses an account without a domain, and writes nothing' {
        $original = Get-Content -Path $file -Raw

        { Set-PSBarConfig -Path $file -ServiceAccount 'gmsa-psbar$' } | Should -Throw -ExpectedMessage "*ServiceAccount*DOMAIN\name*"

        Get-Content -Path $file -Raw | Should -Be $original
    }
}

Describe 'Rights of a gMSA as ServiceAccount' {
    BeforeEach {
        Mock -ModuleName PSBar -CommandName Write-PSBarLog -MockWith { }
        Mock -ModuleName PSBar -CommandName Get-PSBarAccountSid -ParameterFilter { $Account -eq $gmsa } -MockWith { $gmsaSid }
    }

    It 'adds the gMSA to Remote Management Users by its SID' {
        Mock -ModuleName PSBar -CommandName Get-LocalGroupMember -MockWith { [PSCustomObject]@{ Name = 'BUILTIN\Administrators'; SID = 'S-1-5-32-544' } }
        Mock -ModuleName PSBar -CommandName Add-LocalGroupMember -MockWith { }

        $result = InModuleScope PSBar -Parameters @{ Account = $gmsa } { Add-PSBarRemoteManagementMember -Account $Account }

        $result.Change | Should -Be 'Added'
        $result.Account | Should -Be $gmsa
        Should -Invoke -ModuleName PSBar -CommandName Add-LocalGroupMember -Times 1 -Exactly -ParameterFilter {
            $values = @($Member | ForEach-Object { if ($_.PSObject.Properties['SID'] -and $_.SID) { [string]$_.SID } else { [string]$_ } })
            ([string]$SID -eq 'S-1-5-32-580') -and ($values -contains $gmsaSid)
        }
    }

    It 'sees a gMSA that is a member already by its SID' {
        Mock -ModuleName PSBar -CommandName Get-LocalGroupMember -MockWith { [PSCustomObject]@{ Name = 'BAR\gmsa-psbar$'; SID = $gmsaSid } }
        Mock -ModuleName PSBar -CommandName Add-LocalGroupMember -MockWith { }

        $result = InModuleScope PSBar -Parameters @{ Account = $gmsa } { Add-PSBarRemoteManagementMember -Account $Account }

        $result.Change | Should -Be 'Unchanged'
        Should -Invoke -ModuleName PSBar -CommandName Add-LocalGroupMember -Times 0 -Exactly
    }

    It 'gives the gMSA Modify on a folder, inherited by subfolders and files' {
        $folder = Join-Path -Path $TestDrive -ChildPath ('data-' + [guid]::NewGuid().ToString('N'))
        $null = New-Item -Path $folder -ItemType Directory
        Mock -ModuleName PSBar -CommandName Get-Acl -MockWith { New-Object -TypeName System.Security.AccessControl.DirectorySecurity }
        Mock -ModuleName PSBar -CommandName Set-Acl -MockWith { }

        $result = InModuleScope PSBar -Parameters @{ Folder = $folder; Account = $gmsa } { Set-PSBarFolderPermission -Path $Folder -Account $Account }

        $result.Change | Should -Be 'Added'
        Should -Invoke -ModuleName PSBar -CommandName Set-Acl -Times 1 -Exactly -ParameterFilter {
            $rules = @($AclObject.GetAccessRules($true, $false, [System.Security.Principal.SecurityIdentifier]) |
                       Where-Object { $_.IdentityReference.Value -eq $gmsaSid })
            ($rules.Count -eq 1) -and
            (($rules[0].FileSystemRights -band [System.Security.AccessControl.FileSystemRights]::Modify) -eq [System.Security.AccessControl.FileSystemRights]::Modify) -and
            ($rules[0].InheritanceFlags -eq [System.Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit')
        }
    }

    It 'gives the gMSA the right to log on as a batch job' {
        $captured = @{ Policy = $null }
        Mock -ModuleName PSBar -CommandName Invoke-PSBarSecedit -MockWith {
            $cfg = $ArgumentList[[array]::IndexOf($ArgumentList, '/cfg') + 1]
            if ($ArgumentList[0] -eq '/export') {
                Set-Content -LiteralPath $cfg -Encoding Unicode -Value @('[Unicode]', 'Unicode=yes', '[Privilege Rights]', 'SeBatchLogonRight = *S-1-5-32-544')
            }
            else {
                $captured.Policy = @(Get-Content -LiteralPath $cfg -Encoding Unicode)
            }
            0
        }

        $result = InModuleScope PSBar -Parameters @{ Account = $gmsa } { Grant-PSBarBatchLogonRight -Account $Account }

        $result.Change | Should -Be 'Added'
        $result.Detail | Should -Be $gmsaSid
        $captured.Policy | Should -Contain "SeBatchLogonRight = *S-1-5-32-544,*$gmsaSid"
    }

    It 'gives the gMSA remoting and Modify on every folder through Grant-PSBarServiceAccess (Install-PSBar)' {
        Mock -ModuleName PSBar -CommandName Add-PSBarRemoteManagementMember -MockWith {
            [PSCustomObject]@{ Target = 'Remote Management Users'; Account = $Account; Change = 'Added'; Detail = 'S-1-5-32-580' }
        }
        Mock -ModuleName PSBar -CommandName Set-PSBarFolderPermission -MockWith {
            [PSCustomObject]@{ Target = $Path; Account = $Account; Change = 'Added'; Detail = 'Modify' }
        }

        $results = @(InModuleScope PSBar -Parameters @{ Account = $gmsa } {
                Grant-PSBarServiceAccess -Account $Account -Path 'C:\ProgramData\PSBar\data', 'C:\ProgramData\PSBar\logs' -RemoteManagement
            })

        $results.Count | Should -Be 3
        Should -Invoke -ModuleName PSBar -CommandName Add-PSBarRemoteManagementMember -Times 1 -Exactly -ParameterFilter { $Account -eq $gmsa }
        Should -Invoke -ModuleName PSBar -CommandName Set-PSBarFolderPermission -Times 2 -Exactly -ParameterFilter { $Account -eq $gmsa }
    }
}

Describe 'Test-PSBarGmsaPasswordAccess' {
    BeforeEach {
        Mock -ModuleName PSBar -CommandName Get-Module -ParameterFilter { $Name -eq 'ActiveDirectory' } -MockWith {
            [PSCustomObject]@{ Name = 'ActiveDirectory' }
        }
        Mock -ModuleName PSBar -CommandName Import-Module -ParameterFilter { $Name -eq 'ActiveDirectory' } -MockWith { }
    }

    It 'is usable when Test-ADServiceAccount returns True, asked with the name without the domain' {
        Mock -ModuleName PSBar -CommandName Test-ADServiceAccount -MockWith { $true }

        $result = InModuleScope PSBar -Parameters @{ Account = $gmsa } { Test-PSBarGmsaPasswordAccess -Account $Account }

        $result.Usable | Should -BeTrue
        $result.Reason | Should -BeNullOrEmpty
        Should -Invoke -ModuleName PSBar -CommandName Test-ADServiceAccount -Times 1 -Exactly -ParameterFilter { $Identity -eq 'gmsa-psbar$' }
    }

    It 'is not usable when Test-ADServiceAccount returns False' {
        Mock -ModuleName PSBar -CommandName Test-ADServiceAccount -MockWith { $false }

        $result = InModuleScope PSBar -Parameters @{ Account = $gmsa } { Test-PSBarGmsaPasswordAccess -Account $Account }

        $result.Usable | Should -BeFalse
        $result.Reason | Should -BeLike 'Test-ADServiceAccount returned False*'
    }

    It 'is not usable, with the reason, when Test-ADServiceAccount fails' {
        Mock -ModuleName PSBar -CommandName Test-ADServiceAccount -MockWith { throw 'Cannot find an object with identity' }

        $result = InModuleScope PSBar -Parameters @{ Account = $gmsa } { Test-PSBarGmsaPasswordAccess -Account $Account }

        $result.Usable | Should -BeFalse
        $result.Reason | Should -BeLike '*Cannot find an object with identity*'
    }

    It 'says so when the ActiveDirectory module is not installed' {
        Mock -ModuleName PSBar -CommandName Get-Module -ParameterFilter { $Name -eq 'ActiveDirectory' } -MockWith { }
        Mock -ModuleName PSBar -CommandName Test-ADServiceAccount -MockWith { $true }

        $result = InModuleScope PSBar -Parameters @{ Account = $gmsa } { Test-PSBarGmsaPasswordAccess -Account $Account }

        $result.Usable | Should -BeFalse
        $result.Reason | Should -BeLike '*RSAT-AD-PowerShell*'
        Should -Invoke -ModuleName PSBar -CommandName Test-ADServiceAccount -Times 0 -Exactly
    }
}
