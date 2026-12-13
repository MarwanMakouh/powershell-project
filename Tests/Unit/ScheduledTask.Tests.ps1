BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

    $moduleVersion = (Import-PowerShellDataFile -Path (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1')).ModuleVersion
    $savedProgramData  = $env:ProgramData
    $savedProgramFiles = $env:ProgramFiles
    $powershell = Join-Path -Path $env:SystemRoot -ChildPath 'System32\WindowsPowerShell\v1.0\powershell.exe'

    # A test password, only for these tests.
    $serviceCredential = New-Object -TypeName System.Management.Automation.PSCredential -ArgumentList @(
        'BAR\svc-psbar', (ConvertTo-SecureString -String 'Test-Only-4711!' -AsPlainText -Force))

    # A registered task as Get-ScheduledTask returns it (only the properties PSBar compares).
    function New-ExistingTask {
        param ([string]$Type = 'DailyRun', [string]$Time = '02:30', [string]$UserId = 'BAR\svc-psbar',
               [string]$LogonType = 'Password', [string]$RunLevel = 'Limited', [string]$TimeLimit = 'PT2H')
        $script = Join-Path -Path $env:ProgramData -ChildPath 'PSBar\bin\Invoke-PSBarTask.ps1'
        [PSCustomObject]@{
            TaskPath  = '\PSBar\'
            TaskName  = "PSBar $Type"
            Actions   = @([PSCustomObject]@{ Execute = $powershell; Arguments = "-NoProfile -NonInteractive -File `"$script`" -Type $Type" })
            Triggers  = @([PSCustomObject]@{ StartBoundary = "2026-12-01T$($Time):00"; DaysInterval = 1 })
            Principal = [PSCustomObject]@{ UserId = $UserId; LogonType = $LogonType; RunLevel = $RunLevel }
            Settings  = [PSCustomObject]@{ ExecutionTimeLimit = $TimeLimit }
        }
    }
}

AfterAll {
    $env:ProgramData  = $savedProgramData
    $env:ProgramFiles = $savedProgramFiles
}

Describe 'Register-PSBarTask' {
    BeforeEach {
        # ProgramData (bin script) and ProgramFiles (module folder) in TestDrive.
        $root = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
        $env:ProgramData  = Join-Path -Path $root -ChildPath 'ProgramData'
        $env:ProgramFiles = Join-Path -Path $root -ChildPath 'ProgramFiles'
        $installed = Join-Path -Path $env:ProgramFiles -ChildPath "WindowsPowerShell\Modules\PSBar\$moduleVersion"
        $null = New-Item -Path $installed -ItemType Directory -Force
        Set-Content -Path (Join-Path -Path $installed -ChildPath 'PSBar.psd1') -Value '@{}'
        $scriptPath = Join-Path -Path $env:ProgramData -ChildPath 'PSBar\bin\Invoke-PSBarTask.ps1'

        Mock -ModuleName PSBar -CommandName Test-PSBarAdministrator -MockWith { $true }
        Mock -ModuleName PSBar -CommandName Assert-PSBarPermission -MockWith { }
        Mock -ModuleName PSBar -CommandName Assert-PSBarHostRole -MockWith { }
        Mock -ModuleName PSBar -CommandName Write-PSBarLog -MockWith { }
        Mock -ModuleName PSBar -CommandName Set-PSBarProtectedFolder -MockWith { $true }
        Mock -ModuleName PSBar -CommandName Get-ExecutionPolicy -MockWith { 'RemoteSigned' }
        # The right itself is tested in the Describe of Grant-PSBarBatchLogonRight below.
        Mock -ModuleName PSBar -CommandName Grant-PSBarBatchLogonRight -MockWith {
            [PSCustomObject]@{ Target = 'SeBatchLogonRight'; Account = $Account; Change = 'Added'; Detail = 'S-1-5-21-1' }
        }
        # The folder rights of the ServiceAccount (version 1.3.0); tested in Gmsa.Tests.ps1.
        Mock -ModuleName PSBar -CommandName Grant-PSBarServiceAccess -MockWith { }
        Mock -ModuleName PSBar -CommandName Set-PSBarSecretFolderPermission -MockWith { $false }
        $scheduleTime = '02:30'
        Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith {
            @{ HostRole = 'Central'; ServiceAccount = 'BAR\svc-psbar'; ScheduleTime = $scheduleTime }
        }

        # ScheduledTasks: no task yet; the New-* cmdlets return what they were given.
        Mock -ModuleName PSBar -CommandName Get-ScheduledTask -MockWith { }
        Mock -ModuleName PSBar -CommandName New-ScheduledTaskAction -MockWith { [PSCustomObject]@{ Execute = $Execute; Argument = $Argument } }
        Mock -ModuleName PSBar -CommandName New-ScheduledTaskTrigger -MockWith { [PSCustomObject]@{ Daily = [bool]$Daily; At = $At } }
        Mock -ModuleName PSBar -CommandName New-ScheduledTaskSettingsSet -MockWith { [PSCustomObject]@{ ExecutionTimeLimit = $ExecutionTimeLimit } }
        Mock -ModuleName PSBar -CommandName New-ScheduledTaskPrincipal -MockWith { [PSCustomObject]@{ UserId = $UserId; LogonType = $LogonType; RunLevel = $RunLevel } }
        # The CIM types of these parameters would refuse the plain objects above.
        Mock -ModuleName PSBar -CommandName Register-ScheduledTask -RemoveParameterType 'Action', 'Trigger', 'Settings', 'Principal' -MockWith { }
    }

    Context 'DailyRun' {
        It 'registers the task in \PSBar\ as the ServiceAccount with its password, daily at ScheduleTime' {
            $result = Register-PSBarTask -Type DailyRun -Credential $serviceCredential

            $result.Status | Should -Be 'Created'
            $result.Account | Should -Be 'BAR\svc-psbar'
            $result.Time | Should -Be '02:30'
            Should -Invoke -ModuleName PSBar -CommandName Register-ScheduledTask -Times 1 -Exactly -ParameterFilter {
                ($TaskPath -eq '\PSBar\') -and ($TaskName -eq 'PSBar DailyRun') -and ($User -eq 'BAR\svc-psbar') -and
                ($Password -eq 'Test-Only-4711!') -and ($RunLevel -eq 'Limited') -and ($null -eq $Principal) -and $Force
            }
            Should -Invoke -ModuleName PSBar -CommandName New-ScheduledTaskTrigger -Times 1 -Exactly -ParameterFilter {
                $Daily -and ($At.ToString('HH:mm') -eq '02:30')
            }
            Should -Invoke -ModuleName PSBar -CommandName New-ScheduledTaskSettingsSet -Times 1 -Exactly -ParameterFilter {
                ($ExecutionTimeLimit -eq [TimeSpan]::FromHours(2)) -and $StartWhenAvailable
            }
        }

        It 'gives the ServiceAccount the right to log on as a batch job, also for an unchanged task' {
            $first = Register-PSBarTask -Type DailyRun -Credential $serviceCredential
            Mock -ModuleName PSBar -CommandName Get-ScheduledTask -MockWith { New-ExistingTask }
            $second = Register-PSBarTask -Type DailyRun

            $first.BatchLogonRight | Should -Be 'Added'
            $second.Status | Should -Be 'Unchanged'
            Should -Invoke -ModuleName PSBar -CommandName Grant-PSBarBatchLogonRight -Times 2 -Exactly -ParameterFilter { $Account -eq 'BAR\svc-psbar' }
        }

        It 'starts the script with powershell.exe, without -ExecutionPolicy Bypass' {
            $null = Register-PSBarTask -Type DailyRun -Credential $serviceCredential

            Should -Invoke -ModuleName PSBar -CommandName New-ScheduledTaskAction -Times 1 -Exactly -ParameterFilter {
                ($Execute -eq $powershell) -and ($Argument -eq "-NoProfile -NonInteractive -File `"$scriptPath`" -Type DailyRun") -and
                ($Argument -notlike '*ExecutionPolicy*')
            }
        }

        It 'writes the task script, which passes the exit code on' {
            $null = Register-PSBarTask -Type DailyRun -Credential $serviceCredential

            $text = Get-Content -Path $scriptPath -Raw
            $text | Should -BeLike '*Import-Module -Name PSBar*'
            $text | Should -BeLike '*Invoke-PSBarScheduledRun*Invoke-PSBarMaintenance*'
            $text | Should -BeLike '*exit $LASTEXITCODE*exit 2*'
            $text | Should -Not -BeLike '*Bypass*'
            # Only SYSTEM and Administrators may change it; Users only read.
            Should -Invoke -ModuleName PSBar -CommandName Set-PSBarProtectedFolder -Times 1 -Exactly -ParameterFilter {
                ($Rule['S-1-5-18'] -eq 'FullControl') -and ($Rule['S-1-5-32-544'] -eq 'FullControl') -and ($Rule['S-1-5-32-545'] -eq 'ReadAndExecute')
            }
        }

        It 'leaves a task with the same settings alone, without needing -Credential' {
            $null = Register-PSBarTask -Type DailyRun -Credential $serviceCredential
            Mock -ModuleName PSBar -CommandName Get-ScheduledTask -MockWith { New-ExistingTask }

            $result = Register-PSBarTask -Type DailyRun

            $result.Status | Should -Be 'Unchanged'
            Should -Invoke -ModuleName PSBar -CommandName Register-ScheduledTask -Times 1 -Exactly
        }

        It 'also sees a task stored with the user name without domain as the same' {
            $null = Register-PSBarTask -Type DailyRun -Credential $serviceCredential
            Mock -ModuleName PSBar -CommandName Get-ScheduledTask -MockWith { New-ExistingTask -UserId 'svc-psbar' }

            (Register-PSBarTask -Type DailyRun).Status | Should -Be 'Unchanged'
        }

        It 'updates a task with another time' {
            $null = Register-PSBarTask -Type DailyRun -Credential $serviceCredential
            Mock -ModuleName PSBar -CommandName Get-ScheduledTask -MockWith { New-ExistingTask -Time '01:00' }

            $result = Register-PSBarTask -Type DailyRun -Credential $serviceCredential

            $result.Status | Should -Be 'Updated'
            Should -Invoke -ModuleName PSBar -CommandName Register-ScheduledTask -Times 2 -Exactly
        }

        It 'registers an unchanged task again with -Force' {
            $null = Register-PSBarTask -Type DailyRun -Credential $serviceCredential
            Mock -ModuleName PSBar -CommandName Get-ScheduledTask -MockWith { New-ExistingTask }

            (Register-PSBarTask -Type DailyRun -Credential $serviceCredential -Force).Status | Should -Be 'Updated'
        }

        It 'asks for -Credential when the task must be created' {
            { Register-PSBarTask -Type DailyRun } | Should -Throw -ExpectedMessage "*-Credential for BAR\svc-psbar*"
            Should -Invoke -ModuleName PSBar -CommandName Register-ScheduledTask -Times 0 -Exactly
        }

        It 'refuses a credential of another account than the ServiceAccount' {
            $other = New-Object -TypeName System.Management.Automation.PSCredential -ArgumentList @(
                'BAR\Administrator', (ConvertTo-SecureString -String 'Test-Only-4711!' -AsPlainText -Force))

            { Register-PSBarTask -Type DailyRun -Credential $other } | Should -Throw -ExpectedMessage "*'BAR\Administrator'*ServiceAccount*'BAR\svc-psbar'*"
            Should -Invoke -ModuleName PSBar -CommandName Register-ScheduledTask -Times 0 -Exactly
        }

        It 'refuses without a ServiceAccount in the configuration' {
            Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith { @{ HostRole = 'Central'; ScheduleTime = '02:30' } }

            { Register-PSBarTask -Type DailyRun -Credential $serviceCredential } | Should -Throw -ExpectedMessage '*no ServiceAccount*'
        }

        It 'refuses on a bar location' {
            Mock -ModuleName PSBar -CommandName Assert-PSBarHostRole -MockWith { throw 'This action needs HostRole Central.' }

            { Register-PSBarTask -Type DailyRun -Credential $serviceCredential } | Should -Throw -ExpectedMessage '*Central*'
            Should -Invoke -ModuleName PSBar -CommandName Register-ScheduledTask -Times 0 -Exactly
        }
    }

    Context 'Maintenance' {
        It 'registers the task as SYSTEM with the highest rights, one hour after ScheduleTime' {
            $result = Register-PSBarTask -Type Maintenance

            $result.Account | Should -Be 'SYSTEM'
            $result.Time | Should -Be '03:30'
            Should -Invoke -ModuleName PSBar -CommandName New-ScheduledTaskPrincipal -Times 1 -Exactly -ParameterFilter {
                ($UserId -eq 'SYSTEM') -and ($LogonType -eq 'ServiceAccount') -and ($RunLevel -eq 'Highest')
            }
            Should -Invoke -ModuleName PSBar -CommandName Register-ScheduledTask -Times 1 -Exactly -ParameterFilter {
                ($TaskName -eq 'PSBar Maintenance') -and ($null -ne $Principal) -and [string]::IsNullOrEmpty($User) -and [string]::IsNullOrEmpty($Password)
            }
            Should -Invoke -ModuleName PSBar -CommandName Assert-PSBarHostRole -Times 0 -Exactly
            # SYSTEM needs no batch logon right.
            Should -Invoke -ModuleName PSBar -CommandName Grant-PSBarBatchLogonRight -Times 0 -Exactly
            $result.BatchLogonRight | Should -BeNullOrEmpty
        }

        It 'runs one hour after a ScheduleTime late in the evening: 23:30 becomes 00:30' {
            $scheduleTime = '23:30'

            (Register-PSBarTask -Type Maintenance).Time | Should -Be '00:30'
        }

        It 'leaves an unchanged Maintenance task alone' {
            $null = Register-PSBarTask -Type Maintenance
            Mock -ModuleName PSBar -CommandName Get-ScheduledTask -MockWith {
                New-ExistingTask -Type Maintenance -Time '03:30' -UserId 'SYSTEM' -LogonType 'ServiceAccount' -RunLevel 'Highest' -TimeLimit 'PT1H'
            }

            (Register-PSBarTask -Type Maintenance).Status | Should -Be 'Unchanged'
        }
    }

    Context 'conditions' {
        It 'stops with a clear error when PSBar is not installed in the module folder for all users' {
            Remove-Item -Path (Join-Path -Path $env:ProgramFiles -ChildPath 'WindowsPowerShell') -Recurse -Force

            { Register-PSBarTask -Type Maintenance } | Should -Throw -ExpectedMessage "*not installed in*WindowsPowerShell\Modules\PSBar\$moduleVersion*-InstallModule*"
            Should -Invoke -ModuleName PSBar -CommandName Register-ScheduledTask -Times 0 -Exactly
        }

        It 'refuses without administrator rights' {
            Mock -ModuleName PSBar -CommandName Test-PSBarAdministrator -MockWith { $false }

            { Register-PSBarTask -Type Maintenance } | Should -Throw -ExpectedMessage '*administrator rights*'
        }

        It 'warns when the execution policy does not allow the script' {
            Mock -ModuleName PSBar -CommandName Get-ExecutionPolicy -MockWith { 'AllSigned' }

            $null = Register-PSBarTask -Type Maintenance -WarningVariable warnings -WarningAction SilentlyContinue

            @($warnings | Where-Object { "$_" -like '*AllSigned*RemoteSigned*' }).Count | Should -Be 1
        }

        It 'registers nothing and writes no script under -WhatIf' {
            $null = Register-PSBarTask -Type Maintenance -WhatIf

            Should -Invoke -ModuleName PSBar -CommandName Register-ScheduledTask -Times 0 -Exactly
            Test-Path -Path $scriptPath | Should -BeFalse
        }
    }
}

Describe 'Unregister-PSBarTask' {
    BeforeEach {
        Mock -ModuleName PSBar -CommandName Test-PSBarAdministrator -MockWith { $true }
        Mock -ModuleName PSBar -CommandName Assert-PSBarPermission -MockWith { }
        Mock -ModuleName PSBar -CommandName Write-PSBarLog -MockWith { }
        Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith { @{ HostRole = 'Central'; ServiceAccount = 'BAR\svc-psbar'; ScheduleTime = '02:30' } }
        Mock -ModuleName PSBar -CommandName Get-ScheduledTask -MockWith { New-ExistingTask }
        Mock -ModuleName PSBar -CommandName Unregister-ScheduledTask -MockWith { }
    }

    It 'removes the task' {
        $result = Unregister-PSBarTask -Type DailyRun -Confirm:$false

        $result.Status | Should -Be 'Removed'
        Should -Invoke -ModuleName PSBar -CommandName Unregister-ScheduledTask -Times 1 -Exactly -ParameterFilter {
            ($TaskPath -eq '\PSBar\') -and ($TaskName -eq 'PSBar DailyRun')
        }
    }

    It 'warns and changes nothing when the task does not exist' {
        Mock -ModuleName PSBar -CommandName Get-ScheduledTask -MockWith { }

        $result = Unregister-PSBarTask -Type Maintenance -Confirm:$false -WarningVariable warnings -WarningAction SilentlyContinue

        $result | Should -BeNullOrEmpty
        $warnings | Should -BeLike '*no task \PSBar\PSBar Maintenance*'
        Should -Invoke -ModuleName PSBar -CommandName Unregister-ScheduledTask -Times 0 -Exactly
    }

    It 'asks for confirmation: ConfirmImpact is High' {
        $binding = (Get-Command -Name Unregister-PSBarTask).ScriptBlock.Attributes |
            Where-Object { $_ -is [System.Management.Automation.CmdletBindingAttribute] }

        $binding.ConfirmImpact | Should -Be 'High'
    }

    It 'removes nothing under -WhatIf' {
        $null = Unregister-PSBarTask -Type DailyRun -WhatIf

        Should -Invoke -ModuleName PSBar -CommandName Unregister-ScheduledTask -Times 0 -Exactly
    }
}

Describe 'Copy-PSBarModule' {
    BeforeEach {
        $env:ProgramFiles = Join-Path -Path $TestDrive -ChildPath ('ProgramFiles-' + [guid]::NewGuid().ToString('N'))
        $target = Join-Path -Path $env:ProgramFiles -ChildPath "WindowsPowerShell\Modules\PSBar\$moduleVersion"
        Mock -ModuleName PSBar -CommandName Write-PSBarLog -MockWith { }
    }

    It 'installs the module, with vendor, in the module folder for all users' {
        $result = InModuleScope PSBar { Copy-PSBarModule }

        $result.Status | Should -Be 'Installed'
        $result.Path | Should -Be $target
        Test-Path -Path (Join-Path -Path $target -ChildPath 'PSBar.psd1') | Should -BeTrue
        Test-Path -Path (Join-Path -Path $target -ChildPath 'vendor\PSSQLite') | Should -BeTrue
        Test-Path -Path "$target.new" | Should -BeFalse
    }

    It 'copies nothing the second time, and replaces a changed installation' {
        $null = InModuleScope PSBar { Copy-PSBarModule }
        (InModuleScope PSBar { Copy-PSBarModule }).Status | Should -Be 'Unchanged'

        Set-Content -Path (Join-Path -Path $target -ChildPath 'PSBar.psm1') -Value '# changed'
        (InModuleScope PSBar { Copy-PSBarModule }).Status | Should -Be 'Updated'
        Get-Content -Path (Join-Path -Path $target -ChildPath 'PSBar.psm1') -Raw | Should -Not -BeLike '# changed*'
        Test-Path -Path "$target.bak" | Should -BeFalse
    }
}

Describe 'Grant-PSBarBatchLogonRight' {
    BeforeEach {
        Mock -ModuleName PSBar -CommandName Write-PSBarLog -MockWith { }
        # NETWORK SERVICE (S-1-5-20) exists on every Windows computer, also in the CI.
        $account = (New-Object -TypeName System.Security.Principal.SecurityIdentifier -ArgumentList 'S-1-5-20').Translate([System.Security.Principal.NTAccount]).Value
        # What secedit /export finds, and what /configure gets.
        $exportLine = 'SeBatchLogonRight = *S-1-5-32-544,*S-1-5-32-551,*S-1-5-32-559'
        $captured = @{ Policy = $null; Calls = 0 }
        Mock -ModuleName PSBar -CommandName Invoke-PSBarSecedit -MockWith {
            $captured.Calls++
            $cfg = $ArgumentList[[array]::IndexOf($ArgumentList, '/cfg') + 1]
            if ($ArgumentList[0] -eq '/export') {
                $lines = @('[Unicode]', 'Unicode=yes', '[Privilege Rights]', 'SeServiceLogonRight = *S-1-5-80-0')
                if ($exportLine) { $lines += $exportLine }
                Set-Content -LiteralPath $cfg -Value $lines -Encoding Unicode
            }
            else {
                $captured.Policy = @(Get-Content -LiteralPath $cfg -Encoding Unicode)
            }
            0
        }
    }

    It 'adds the account to SeBatchLogonRight and keeps the accounts that had it' {
        $result = InModuleScope PSBar -Parameters @{ Account = $account } { Grant-PSBarBatchLogonRight -Account $Account }

        $result.Change | Should -Be 'Added'
        $result.Detail | Should -Be 'S-1-5-20'
        $captured.Policy | Should -Contain 'SeBatchLogonRight = *S-1-5-32-544,*S-1-5-32-551,*S-1-5-32-559,*S-1-5-20'
        # Only this right is in the policy that is applied: the other user rights stay as they are.
        @($captured.Policy | Where-Object { $_ -like 'Se*' }).Count | Should -Be 1
        Should -Invoke -ModuleName PSBar -CommandName Invoke-PSBarSecedit -Times 1 -Exactly -ParameterFilter {
            ($ArgumentList[0] -eq '/configure') -and ($ArgumentList -contains 'USER_RIGHTS')
        }
    }

    It 'changes nothing when the account has the right already' {
        $exportLine = 'SeBatchLogonRight = *S-1-5-32-544,*S-1-5-20'

        $result = InModuleScope PSBar -Parameters @{ Account = $account } { Grant-PSBarBatchLogonRight -Account $Account }

        $result.Change | Should -Be 'Unchanged'
        $captured.Calls | Should -Be 1
    }

    It 'makes the line when nobody has the right yet' {
        $exportLine = $null

        $null = InModuleScope PSBar -Parameters @{ Account = $account } { Grant-PSBarBatchLogonRight -Account $Account }

        $captured.Policy | Should -Contain 'SeBatchLogonRight = *S-1-5-20'
    }

    It 'throws when secedit /configure fails' {
        Mock -ModuleName PSBar -CommandName Invoke-PSBarSecedit -ParameterFilter { $ArgumentList[0] -eq '/configure' } -MockWith { 1 }

        { InModuleScope PSBar -Parameters @{ Account = $account } { Grant-PSBarBatchLogonRight -Account $Account } } |
            Should -Throw -ExpectedMessage '*secedit /configure failed (exit code 1)*'
    }

    It 'changes nothing under -WhatIf' {
        $null = InModuleScope PSBar -Parameters @{ Account = $account } { Grant-PSBarBatchLogonRight -Account $Account -WhatIf }

        $captured.Policy | Should -BeNullOrEmpty
    }

    It 'refuses an account that does not exist' {
        { InModuleScope PSBar { Grant-PSBarBatchLogonRight -Account 'PSBARTEST\does-not-exist-4711' } } | Should -Throw -ExpectedMessage '*was not found*'
        $captured.Calls | Should -Be 0
    }
}
