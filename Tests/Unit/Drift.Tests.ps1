BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

    # One drift object, as Get-PSBarDrift returns it.
    function New-TestDrift {
        param ([string]$HostName, [string]$Resource, $InDesiredState = $false, [bool]$Reachable = $true, [string]$Message = '')
        $severity = $null
        if ($Resource) { $severity = 'Critical' }
        [PSCustomObject]@{
            PSTypeName = 'PSBar.Drift'; HostName = $HostName; Reachable = $Reachable; InDesiredState = $InDesiredState
            Resource = $(if ($Resource) { $Resource } else { $null }); Severity = $severity
            Expected = "$Resource as desired"; Actual = "$Resource drifted"; Message = $Message
        }
    }

    # The central configuration, as the file would give it.
    $script:central = @{
        HostRole  = 'Central'
        Endpoints = @(@{ HostName = 'PSBAR-CAFE'; LocationName = 'Cafetaria' }, @{ HostName = 'PSBAR-AFD1'; LocationName = 'Afdelingsbar' })
    }
}

Describe 'Test-PSBarConfiguration' {
    BeforeEach {
        Mock -ModuleName PSBar -CommandName Assert-PSBarHostRole -MockWith { }
        Mock -ModuleName PSBar -CommandName Assert-PSBarPermission -MockWith { }
        Mock -ModuleName PSBar -CommandName Write-PSBarLog -MockWith { }
        Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith { @{ HostRole = 'Central'; ThrottleLimit = 5; Endpoints = $script:central.Endpoints } }
        Mock -ModuleName PSBar -CommandName Resolve-PSBarConfigPath -MockWith { 'C:\PSBarTest\PSBar.config.psd1' }
        Mock -ModuleName PSBar -CommandName Import-PowerShellDataFile -ParameterFilter { $Path -eq 'C:\PSBarTest\PSBar.config.psd1' } -MockWith { $script:central }

        # What each host has, per resource: good, bad, unknown or throw.
        $script:state = @{
            'PSBAR-CAFE' = @{ Alpha = 'good'; Beta = 'good' }
            'PSBAR-AFD1' = @{ Alpha = 'good'; Beta = 'good' }
        }
        # The desired state carries the state of the test, so the Get on the
        # "host" can read it.
        Mock -ModuleName PSBar -CommandName Get-PSBarDesiredState -MockWith {
            [PSCustomObject]@{ PSTypeName = 'PSBar.DesiredState'; HostName = $HostName; Alpha = $script:state[$HostName].Alpha; Beta = $script:state[$HostName].Beta }
        }
        # Two resources that follow the contract.
        Mock -ModuleName PSBar -CommandName Get-PSBarDesiredStateResource -MockWith {
            foreach ($name in 'Alpha', 'Beta') {
                $severity = 'Critical'
                if ($name -eq 'Beta') { $severity = 'Warning' }
                @{
                    Name      = $name
                    Severity  = $severity
                    SetRunsOn = 'Host'
                    Get       = [scriptblock]::Create(@"
param (`$Desired)
`$value = [string]`$Desired.$name
if (`$value -eq 'throw') { throw 'The state cannot be read.' }
`$unknown = ''
if (`$value -eq 'unknown') { `$unknown = 'No right to read it.' }
New-Object -TypeName PSObject -Property @{ Value = `$value; Unknown = `$unknown }
"@)
                    Test      = { param ($Desired, $Actual) [string]$Actual.Value -eq 'good' }
                    Set       = { param ($Desired) }
                    Report    = { param ($Desired, $Actual) @{ Expected = 'good'; Actual = $(if ($Actual) { [string]$Actual.Value } else { 'unknown' }) } }
                }
            }
        }

        # Remoting: run the scriptblock here, once per host, as that host.
        $script:offline = @()
        Mock -ModuleName PSBar -CommandName Invoke-Command -MockWith {
            foreach ($computer in $ComputerName) {
                if ($script:offline -contains $computer) {
                    # -ErrorAction Continue: as a real Invoke-Command, a non-terminating error.
                    Write-Error -Message "[$computer] Connecting to remote server $computer failed: WinRM cannot complete the operation." -TargetObject $computer -ErrorAction Continue
                    continue
                }
                $saved = $env:COMPUTERNAME
                try {
                    $env:COMPUTERNAME = $computer
                    & $ScriptBlock @ArgumentList | ForEach-Object { $_ | Add-Member -NotePropertyName PSComputerName -NotePropertyValue $computer -Force -PassThru }
                }
                finally {
                    $env:COMPUTERNAME = $saved
                }
            }
        }
    }

    It 'refuses without the Admin role, before contacting any host' {
        Mock -ModuleName PSBar -CommandName Assert-PSBarPermission -MockWith { throw 'Access denied: this action needs the role Admin.' }

        { Test-PSBarConfiguration } | Should -Throw -ExpectedMessage '*Admin*'
        Should -Invoke -ModuleName PSBar -CommandName Invoke-Command -Times 0 -Exactly
    }

    It 'gives one object per host with InDesiredState true when nothing drifted, from one parallel call' {
        $results = @(Test-PSBarConfiguration)

        $results.Count | Should -Be 2
        $results[0].PSObject.TypeNames | Should -Contain 'PSBar.Drift'
        ($results | ForEach-Object { "$($_.HostName)|$($_.Reachable)|$($_.InDesiredState)|$($_.Resource)" }) | Should -Be @('PSBAR-CAFE|True|True|', 'PSBAR-AFD1|True|True|')
        Should -Invoke -ModuleName PSBar -CommandName Invoke-Command -Times 1 -Exactly -ParameterFilter { (@($ComputerName).Count -eq 2) -and ($ThrottleLimit -eq 5) }
    }

    It 'gives one object per drift, with the severity, what was expected and what was found' {
        $script:state['PSBAR-CAFE'].Alpha = 'bad'
        $script:state['PSBAR-CAFE'].Beta = 'bad'

        $results = @(Test-PSBarConfiguration)

        $cafe = @($results | Where-Object { $_.HostName -eq 'PSBAR-CAFE' })
        $cafe.Count | Should -Be 2
        ($cafe | ForEach-Object { "$($_.Resource)|$($_.Severity)|$($_.InDesiredState)|$($_.Expected)|$($_.Actual)" }) | Should -Be @('Alpha|Critical|False|good|bad', 'Beta|Warning|False|good|bad')
        @($results | Where-Object { $_.HostName -eq 'PSBAR-AFD1' }).InDesiredState | Should -BeTrue
    }

    It 'gives an unreachable host an object with Reachable false, without an error' {
        $script:offline = @('PSBAR-AFD1')

        { $script:results = @(Test-PSBarConfiguration) } | Should -Not -Throw

        $afd1 = $script:results | Where-Object { $_.HostName -eq 'PSBAR-AFD1' }
        $afd1.Reachable | Should -BeFalse
        $afd1.Message | Should -BeLike 'Unreachable:*WinRM*'
        ($script:results | Where-Object { $_.HostName -eq 'PSBAR-CAFE' }).InDesiredState | Should -BeTrue
    }

    It 'reports a resource that cannot be read as not checked, not as drift' {
        $script:state['PSBAR-CAFE'].Alpha = 'unknown'
        $script:state['PSBAR-CAFE'].Beta = 'throw'

        $cafe = @(Test-PSBarConfiguration -ComputerName 'PSBAR-CAFE')

        $cafe.Count | Should -Be 2
        $cafe[0].InDesiredState | Should -BeNullOrEmpty
        $cafe[1].InDesiredState | Should -BeNullOrEmpty
        $cafe[0].Resource | Should -Be 'Alpha'
        $cafe[0].Message | Should -Be 'No right to read it.'
        $cafe[1].Message | Should -Be 'Get failed: The state cannot be read.'
    }

    It 'gives an error for a host without a desired state, and still checks the others' {
        Mock -ModuleName PSBar -CommandName Get-PSBarDesiredState -ParameterFilter { $HostName -eq 'PSBAR-AFD1' } -MockWith {
            throw 'PSBAR-AFD1 has no Location row in the central database: it was never installed.'
        }

        $results = @(Test-PSBarConfiguration -ErrorVariable problems -ErrorAction SilentlyContinue)

        $results.Count | Should -Be 1
        $results[0].HostName | Should -Be 'PSBAR-CAFE'
        # -ErrorVariable also collects the same error from the nested calls: look for the message.
        @($problems | Where-Object { "$_" -like '*PSBAR-AFD1*never installed*' }).Count | Should -BeGreaterThan 0
    }

    It 'checks only the resources asked for' {
        $script:state['PSBAR-CAFE'].Beta = 'bad'

        $null = Test-PSBarConfiguration -ComputerName 'PSBAR-CAFE' -Resource ModuleVersion

        Should -Invoke -ModuleName PSBar -CommandName Get-PSBarDesiredStateResource -Times 1 -Exactly -ParameterFilter { (@($Name) -join ',') -eq 'ModuleVersion' }
    }
}

Describe 'Repair-PSBarEndpoint' {
    BeforeEach {
        Mock -ModuleName PSBar -CommandName Assert-PSBarHostRole -MockWith { }
        Mock -ModuleName PSBar -CommandName Assert-PSBarPermission -MockWith { }
        Mock -ModuleName PSBar -CommandName Write-PSBarLog -MockWith { }
        Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith { @{ HostRole = 'Central'; ThrottleLimit = 5; Endpoints = $script:central.Endpoints } }
        Mock -ModuleName PSBar -CommandName Resolve-PSBarConfigPath -MockWith { 'C:\PSBarTest\PSBar.config.psd1' }
        Mock -ModuleName PSBar -CommandName Import-PowerShellDataFile -ParameterFilter { $Path -eq 'C:\PSBarTest\PSBar.config.psd1' } -MockWith { $script:central }
        Mock -ModuleName PSBar -CommandName Get-PSBarDesiredState -MockWith { [PSCustomObject]@{ PSTypeName = 'PSBar.DesiredState'; HostName = $HostName } }

        # Every Set leaves a line in this list, so the order can be checked.
        $script:setLog = New-Object -TypeName System.Collections.ArrayList
        Mock -ModuleName PSBar -CommandName Get-PSBarDesiredStateResource -MockWith {
            @{ Name = 'ModuleVersion'; Severity = 'Critical'; SetRunsOn = 'Central'; Get = { param ($Desired) }; Test = { param ($Desired, $Actual) }; Report = { param ($Desired, $Actual) }
               Set = { param ($Desired) $null = $script:setLog.Add("ModuleVersion on the central host for $($Desired.HostName)") } }
            foreach ($name in 'Configuration', 'SchemaVersion', 'MaintenanceTask') {
                @{ Name = $name; Severity = 'Critical'; SetRunsOn = 'Host'; Get = { param ($Desired) }; Test = { param ($Desired, $Actual) }; Report = { param ($Desired, $Actual) }
                   Set = [scriptblock]::Create("param (`$Desired) 'SET:$name'") }
            }
        }
        # A Set on a host goes through Invoke-Command, as text.
        $script:failing = @()
        Mock -ModuleName PSBar -CommandName Invoke-Command -MockWith {
            $name = ([regex]::Match($ScriptBlock.ToString(), 'SET:(\w+)')).Groups[1].Value
            if ($script:failing -contains $name) { throw "Set of $name failed on $ComputerName." }
            $null = $script:setLog.Add("$name on $ComputerName")
        }

        # The drift before the repair, and when it is checked again.
        $script:before = @()
        $script:after  = @((New-TestDrift -HostName 'PSBAR-CAFE' -InDesiredState $true), (New-TestDrift -HostName 'PSBAR-AFD1' -InDesiredState $true))
        $script:driftCalls = 0
        Mock -ModuleName PSBar -CommandName Get-PSBarDrift -MockWith {
            $script:driftCalls++
            if ($script:driftCalls -eq 1) { $script:before } else { $script:after }
        }
    }

    It 'does nothing for a host without drift: idempotent' {
        $script:before = @((New-TestDrift -HostName 'PSBAR-CAFE' -InDesiredState $true), (New-TestDrift -HostName 'PSBAR-AFD1' -InDesiredState $true))

        $results = @(Repair-PSBarEndpoint)

        $results.Count | Should -Be 0
        $script:setLog.Count | Should -Be 0
        Should -Invoke -ModuleName PSBar -CommandName Invoke-Command -Times 0 -Exactly
        Should -Invoke -ModuleName PSBar -CommandName Get-PSBarDrift -Times 1 -Exactly
    }

    It 'changes nothing under -WhatIf' {
        $script:before = @((New-TestDrift -HostName 'PSBAR-CAFE' -Resource 'ModuleVersion'), (New-TestDrift -HostName 'PSBAR-CAFE' -Resource 'Configuration'))

        $results = @(Repair-PSBarEndpoint -WhatIf)

        $results.Count | Should -Be 0
        $script:setLog.Count | Should -Be 0
        Should -Invoke -ModuleName PSBar -CommandName Invoke-Command -Times 0 -Exactly
        Should -Invoke -ModuleName PSBar -CommandName Get-PSBarDrift -Times 1 -Exactly
    }

    It 'runs the Sets in the fixed order, ModuleVersion first, and checks again' {
        $script:before = @(
            (New-TestDrift -HostName 'PSBAR-CAFE' -Resource 'MaintenanceTask')
            (New-TestDrift -HostName 'PSBAR-CAFE' -Resource 'SchemaVersion')
            (New-TestDrift -HostName 'PSBAR-CAFE' -Resource 'ModuleVersion')
            (New-TestDrift -HostName 'PSBAR-CAFE' -Resource 'Configuration')
            (New-TestDrift -HostName 'PSBAR-AFD1' -InDesiredState $true)
        )

        $results = @(Repair-PSBarEndpoint)

        @($script:setLog) | Should -Be @(
            'ModuleVersion on the central host for PSBAR-CAFE'
            'Configuration on PSBAR-CAFE'
            'SchemaVersion on PSBAR-CAFE'
            'MaintenanceTask on PSBAR-CAFE'
        )
        $results[0].PSObject.TypeNames | Should -Contain 'PSBar.RepairResult'
        ($results | ForEach-Object { "$($_.Resource)|$($_.Status)" }) | Should -Be @('ModuleVersion|Repaired', 'Configuration|Repaired', 'SchemaVersion|Repaired', 'MaintenanceTask|Repaired')
        $results[0].Before | Should -Be 'ModuleVersion drifted'
        $results[0].After | Should -Be 'ModuleVersion as desired'
        Should -Invoke -ModuleName PSBar -CommandName Get-PSBarDrift -Times 1 -Exactly -ParameterFilter { (@($HostName) -join ',') -eq 'PSBAR-CAFE' }
    }

    It 'goes on after a Set that fails, and reports what is still not as desired' {
        $script:before = @(
            (New-TestDrift -HostName 'PSBAR-CAFE' -Resource 'Configuration')
            (New-TestDrift -HostName 'PSBAR-CAFE' -Resource 'SchemaVersion')
            (New-TestDrift -HostName 'PSBAR-AFD1' -Resource 'MaintenanceTask')
        )
        $script:failing = @('Configuration')
        $script:after = @(
            (New-TestDrift -HostName 'PSBAR-CAFE' -Resource 'Configuration')
            (New-TestDrift -HostName 'PSBAR-CAFE' -Resource 'SchemaVersion')
            (New-TestDrift -HostName 'PSBAR-AFD1' -InDesiredState $true)
        )

        $results = @(Repair-PSBarEndpoint)

        @($script:setLog) | Should -Be @('SchemaVersion on PSBAR-CAFE', 'MaintenanceTask on PSBAR-AFD1')
        $failed = $results | Where-Object { $_.Resource -eq 'Configuration' }
        $failed.Status | Should -Be 'Failed'
        $failed.Message | Should -Be 'Set of Configuration failed on PSBAR-CAFE.'
        ($results | Where-Object { $_.Resource -eq 'SchemaVersion' }).Status | Should -Be 'NotRepaired'
        ($results | Where-Object { $_.Resource -eq 'MaintenanceTask' }).Status | Should -Be 'Repaired'
    }

    It 'reports an unreachable host and repairs nothing there, and leaves what could not be checked alone' {
        $script:before = @(
            (New-TestDrift -HostName 'PSBAR-CAFE' -Reachable $false -InDesiredState $null -Message 'Unreachable: WinRM cannot complete the operation.')
            (New-TestDrift -HostName 'PSBAR-AFD1' -Resource 'MaintenanceTask' -InDesiredState $null -Message 'No right to read it.')
        )

        $results = @(Repair-PSBarEndpoint)

        $results.Count | Should -Be 1
        $results[0].HostName | Should -Be 'PSBAR-CAFE'
        $results[0].Status | Should -Be 'Unreachable'
        $script:setLog.Count | Should -Be 0
    }
}
