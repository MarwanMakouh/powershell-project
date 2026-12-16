BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force
    $savedProgramData = $env:ProgramData

    $script:resources = @{}
    foreach ($resource in @(InModuleScope PSBar { Get-PSBarDesiredStateResource })) {
        $script:resources[$resource.Name] = $resource
    }

    # Runs one part of a resource as remoting does: Invoke-Command sends a
    # scriptblock as text, so it runs without the functions of this module.
    # The copy made from the text resolves its commands here, in the test,
    # where the mocks of this file are.
    function Invoke-ResourcePart {
        param ([string]$Resource, [ValidateSet('Get', 'Test', 'Set', 'Report')][string]$Part, [object[]]$ArgumentList)
        $block = [scriptblock]::Create($script:resources[$Resource][$Part].ToString())
        & $block @ArgumentList
    }

    # A stand-in for the PSBar module on a bar location, for the scriptblocks
    # that import it there (Import-Module -PassThru, then & $module { ... }).
    # A PSModuleInfo made like this exports nothing into the session, so the
    # real PSBar commands of the other test files stay untouched.
    function New-FakePSBar {
        $module = New-Object -TypeName System.Management.Automation.PSModuleInfo -ArgumentList $false
        . $module {
            $script:calls  = New-Object -TypeName System.Collections.ArrayList
            $script:schema = 0
            function Register-PSBarTask {
                [CmdletBinding(SupportsShouldProcess = $true)]
                param ($Type, [switch]$Force)
                $null = $script:calls.Add([PSCustomObject]@{ Command = 'Register-PSBarTask'; Type = $Type; Force = [bool]$Force })
            }
            function Register-PSBarEventSource {
                [CmdletBinding()]
                param ($Source)
                $null = $script:calls.Add([PSCustomObject]@{ Command = 'Register-PSBarEventSource'; Source = $Source })
            }
            function Grant-PSBarServiceAccess {
                [CmdletBinding()]
                param ($Account, $Path, [switch]$RemoteManagement)
                $null = $script:calls.Add([PSCustomObject]@{ Command = 'Grant-PSBarServiceAccess'; Account = $Account; Path = $Path; RemoteManagement = [bool]$RemoteManagement })
            }
            function Initialize-PSBarDatabase {
                [CmdletBinding()]
                param ($Path)
                $null = $script:calls.Add([PSCustomObject]@{ Command = 'Initialize-PSBarDatabase'; Path = $Path })
            }
            function Get-PSBarShortcutDefinition {
                [CmdletBinding()]
                param ($HostRole)
                @{ Name = 'PSBar Tellen'; Program = 'powershell.exe'; Arguments = '-NoProfile -WindowStyle Hidden -Command "Show-PSBarDashboard"'; Description = 'test' }
            }
            function Grant-PSBarRoleAccess {
                [CmdletBinding()]
                param ($Path)
                $null = $script:calls.Add([PSCustomObject]@{ Command = 'Grant-PSBarRoleAccess'; Path = $Path })
            }
            function Set-PSBarStartMenuShortcut {
                [CmdletBinding(SupportsShouldProcess = $true)]
                param ($Name, $Arguments, $Description)
                $null = $script:calls.Add([PSCustomObject]@{ Command = 'Set-PSBarStartMenuShortcut'; Name = $Name; Arguments = $Arguments })
            }
            function Invoke-PSBarQuery {
                [CmdletBinding()]
                param ($DataSource, $Query, $As)
                $null = $script:calls.Add([PSCustomObject]@{ Command = 'Invoke-PSBarQuery'; DataSource = $DataSource; Query = $Query })
                $script:schema
            }
        }
        $module
    }

    # The configuration of the cafetaria, as Install-PSBar would write it on 1 December.
    $script:configText = InModuleScope PSBar {
        $config = [ordered]@{
            HostRole     = 'Endpoint'
            LocationName = 'Cafetaria'
            LocationId   = 'd6306b46-e714-434c-8991-d98f2c0c96b7'
            DataPath     = '%ProgramData%\PSBar\data'
            Categories   = @('Bier', 'Wijn')
        }
        ConvertTo-PSBarEndpointConfigText -Config $config -WrittenUtc ([DateTime]::new(2026, 12, 1, 10, 0, 0, [DateTimeKind]::Utc))
    }
    $script:configHash = InModuleScope PSBar -Parameters @{ Text = $script:configText } {
        param ($Text)
        Get-PSBarConfigurationHash -Text $Text
    }

    # The desired state of the cafetaria; a test changes what it needs.
    function New-TestDesired {
        [PSCustomObject]@{
            PSTypeName        = 'PSBar.DesiredState'
            HostName          = 'PSBAR-CAFE'
            LocationName      = 'Cafetaria'
            LocationId        = 'd6306b46-e714-434c-8991-d98f2c0c96b7'
            ModuleVersion     = '1.1.0'
            SchemaVersion     = 6
            ConfigurationText = $script:configText
            ConfigurationHash = $script:configHash
            DataPath          = '%ProgramData%\PSBar\data'
            LogPath           = '%ProgramData%\PSBar\logs'
            EventLogSource    = 'PSBar'
            ServiceAccount    = 'BAR\svc-psbar'
            TaskPath          = '\PSBar\'
            TaskName          = 'PSBar Maintenance'
            TaskTime          = '03:30'
            RoleGroups        = @('BAR\PSBar-Admins', 'BAR\PSBar-Managers', 'BAR\PSBar-Tellers')
            ShortcutName      = 'PSBar Tellen'
            ShortcutProgram   = 'powershell.exe'
            ShortcutArguments = '-NoProfile -WindowStyle Hidden -Command "Show-PSBarDashboard"'
        }
    }

    # The local account cmdlets are not loaded in every PowerShell 7 session.
    # Pester can only mock a command that exists, so a stub stands in for it.
    $script:stubs = @()
    if (-not (Get-Command -Name Get-LocalGroupMember -ErrorAction SilentlyContinue)) {
        function global:Get-LocalGroupMember { [CmdletBinding()] param ($SID, $Group) }
        $script:stubs += 'Get-LocalGroupMember'
    }
}

AfterAll {
    $env:ProgramData = $savedProgramData
    foreach ($name in $script:stubs) { Remove-Item -Path "Function:\$name" -ErrorAction SilentlyContinue }
}

Describe 'Get-PSBarDesiredStateResource' {
    It 'returns the eight resources, with their severity and where Set runs' {
        $table = @(InModuleScope PSBar { Get-PSBarDesiredStateResource }) | ForEach-Object { "$($_.Name)|$($_.Severity)|$($_.SetRunsOn)" }

        $table | Should -Be @(
            'Configuration|Critical|Host'
            'EventLogSource|Warning|Host'
            'MaintenanceTask|Warning|Host'
            'ModuleVersion|Critical|Central'
            'RoleGroupAccess|Critical|Host'
            'SchemaVersion|Critical|Host'
            'ServiceAccountAccess|Critical|Host'
            'StartMenuShortcut|Warning|Host'
        )
    }

    It 'gives every scriptblock of every resource the parameters of the contract' {
        foreach ($resourceName in $script:resources.Keys) {
            $resource = $script:resources[$resourceName]
            foreach ($part in 'Get', 'Set') {
                @($resource[$part].Ast.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath }) | Should -Be @('Desired') -Because "$part of $resourceName has param (`$Desired)"
            }
            foreach ($part in 'Test', 'Report') {
                @($resource[$part].Ast.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath }) | Should -Be @('Desired', 'Actual') -Because "$part of $resourceName has param (`$Desired, `$Actual)"
            }
        }
    }

    It 'lets the scriptblocks of every resource run without the private functions of PSBar, as remoting does' {
        # A private function is only allowed inside & $module { ... }: there the
        # scriptblock imported the installed PSBar on the bar location first.
        $private = @(Get-ChildItem -Path (Join-Path -Path $repoRoot -ChildPath 'PSBar\Private') -Filter '*.ps1' -File -Recurse | ForEach-Object { $_.BaseName })
        foreach ($resourceName in $script:resources.Keys) {
            foreach ($part in 'Get', 'Test', 'Set', 'Report') {
                $errors = $null
                $ast = [System.Management.Automation.Language.Parser]::ParseInput($script:resources[$resourceName][$part].ToString(), [ref]$null, [ref]$errors)
                @($errors).Count | Should -Be 0 -Because "$part of $resourceName parses as text on its own"

                $calls = $ast.FindAll({ param ($node) $node -is [System.Management.Automation.Language.CommandAst] }, $true)
                foreach ($call in @($calls | Where-Object { $private -contains $_.GetCommandName() })) {
                    $insideModule = $false
                    for ($node = $call.Parent; $null -ne $node; $node = $node.Parent) {
                        if (($node -is [System.Management.Automation.Language.ScriptBlockExpressionAst]) -and
                            ($node.Parent -is [System.Management.Automation.Language.CommandAst]) -and
                            ($node.Parent.InvocationOperator -eq 'Ampersand') -and
                            ([string]$node.Parent.CommandElements[0] -eq '$module')) {
                            $insideModule = $true
                            break
                        }
                    }
                    $insideModule | Should -BeTrue -Because "$part of $resourceName calls the private $($call.GetCommandName()) only inside & `$module { }"
                }
            }
        }
    }

    It 'gives the Report of every resource an expected and an actual text, also when Get failed' {
        foreach ($resourceName in $script:resources.Keys) {
            $report = Invoke-ResourcePart -Resource $resourceName -Part Report -ArgumentList (New-TestDesired), $null

            [string]$report.Expected | Should -Not -BeNullOrEmpty -Because "the Report of $resourceName has an expected text"
            $report.Actual | Should -Be 'unknown' -Because "the Report of $resourceName says unknown when Get failed"
        }
    }

    It 'stops with the name of the file when a resource breaks the contract' {
        $folder = Join-Path -Path $TestDrive -ChildPath 'broken'
        $null = New-Item -Path $folder -ItemType Directory -Force
        Set-Content -Path (Join-Path -Path $folder -ChildPath 'Get-PSBarBrokenResource.ps1') -Value '# test'

        $problem = InModuleScope PSBar -Parameters @{ Folder = $folder } {
            param ($Folder)
            function Get-PSBarBrokenResource { @{ Name = 'Broken'; Severity = 'Fatal'; SetRunsOn = 'Host'; Get = {}; Test = {}; Set = 'no scriptblock'; Report = {} } }
            try { Get-PSBarDesiredStateResource -Path $Folder; $null }
            catch { $_.Exception.Message }
        }

        $problem | Should -BeLike '*Get-PSBarBrokenResource.ps1*'
        $problem | Should -BeLike "*Severity must be 'Critical' or 'Warning'*"
        $problem | Should -BeLike '*Set must be a scriptblock*'
    }

    It 'returns only the resources asked for, and refuses an unknown name' {
        $names = @(InModuleScope PSBar { Get-PSBarDesiredStateResource -Name SchemaVersion, ModuleVersion }) | ForEach-Object { $_.Name }
        $names | Should -Be @('ModuleVersion', 'SchemaVersion')

        { InModuleScope PSBar { Get-PSBarDesiredStateResource -Name Nope } } | Should -Throw -ExpectedMessage "*no resource 'Nope'*"
    }
}

Describe 'Get-PSBarDesiredState' {
    BeforeAll {
        $central = Import-PowerShellDataFile -Path (Join-Path -Path $repoRoot -ChildPath 'Config\PSBar.config.example.psd1')
        $central.HostRole       = 'Central'
        $central.ServiceAccount = 'BAR\svc-psbar'
        $central.ScheduleTime   = '02:30'
        $manifest = Import-PowerShellDataFile -Path (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1')
        $highest = @(Get-ChildItem -Path (Join-Path -Path $repoRoot -ChildPath 'PSBar\Data\schema') -Filter '*.sql' |
                     ForEach-Object { [int]($_.Name -replace '^(\d+)_.*$', '$1') } | Sort-Object)[-1]
    }

    BeforeEach {
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -like '*FROM Location WHERE HostName*' } -MockWith {
            if ($SqlParameters.HostName -eq 'PSBAR-CAFE') { 'd6306b46-e714-434c-8991-d98f2c0c96b7' }
        }
    }

    It 'takes the version and the highest migration of the module, and the Maintenance task one hour after ScheduleTime' {
        $desired = InModuleScope PSBar -Parameters @{ Central = $central } { param ($Central) Get-PSBarDesiredState -HostName 'PSBAR-CAFE' -CentralConfig $Central }

        $desired.PSObject.TypeNames | Should -Contain 'PSBar.DesiredState'
        $desired.HostName | Should -Be 'PSBAR-CAFE'
        $desired.LocationName | Should -Be 'Cafetaria'
        $desired.LocationId | Should -Be 'd6306b46-e714-434c-8991-d98f2c0c96b7'
        $desired.ModuleVersion | Should -Be $manifest.ModuleVersion
        $desired.SchemaVersion | Should -Be $highest
        $desired.TaskPath | Should -Be '\PSBar\'
        $desired.TaskName | Should -Be 'PSBar Maintenance'
        $desired.TaskTime | Should -Be '03:30'
        $desired.EventLogSource | Should -Be 'PSBar'
        $desired.ServiceAccount | Should -Be 'BAR\svc-psbar'
        # Expanded on the bar location, not here.
        $desired.DataPath | Should -Be '%ProgramData%\PSBar\data'
        $desired.ShortcutName | Should -Be 'PSBar Tellen'
        $desired.ShortcutProgram | Should -Be 'powershell.exe'
        # Every group of the three roles, once.
        $expectedGroups = @(@($central.Roles.Teller) + @($central.Roles.Manager) + @($central.Roles.Admin) | Sort-Object -Unique)
        @($desired.RoleGroups) | Should -Be $expectedGroups
        $desired.ShortcutArguments | Should -Be '-NoProfile -WindowStyle Hidden -Command "Show-PSBarDashboard"'
    }

    It 'generates the configuration file of the bar location, with its hash' {
        $desired = InModuleScope PSBar -Parameters @{ Central = $central } { param ($Central) Get-PSBarDesiredState -HostName 'PSBAR-CAFE' -CentralConfig $Central }

        # ConvertTo-PSBarPsd1 lines up the = signs, so there can be more spaces before them.
        $desired.ConfigurationText | Should -Match "HostRole\s+= 'Endpoint'"
        $desired.ConfigurationText | Should -Match "LocationName\s+= 'Cafetaria'"
        $desired.ConfigurationText | Should -Match "LocationId\s+= 'd6306b46-e714-434c-8991-d98f2c0c96b7'"
        $desired.ConfigurationHash | Should -Match '^[0-9A-F]{64}$'
        $hash = InModuleScope PSBar -Parameters @{ Text = $desired.ConfigurationText } { param ($Text) Get-PSBarConfigurationHash -Text $Text }
        $desired.ConfigurationHash | Should -Be $hash
    }

    It 'refuses a host that is not in Endpoints, and a host without a Location row' {
        { InModuleScope PSBar -Parameters @{ Central = $central } { param ($Central) Get-PSBarDesiredState -HostName 'PSBAR-NOPE' -CentralConfig $Central } } |
            Should -Throw -ExpectedMessage '*not in Endpoints*'
        { InModuleScope PSBar -Parameters @{ Central = $central } { param ($Central) Get-PSBarDesiredState -HostName 'PSBAR-AFD1' -CentralConfig $Central } } |
            Should -Throw -ExpectedMessage '*never installed*'
    }
}

Describe 'Get-PSBarConfigurationHash' {
    It 'ignores the comment lines with the time of writing, empty lines and the line endings' {
        $later = InModuleScope PSBar {
            ConvertTo-PSBarEndpointConfigText -Config ([ordered]@{
                    HostRole = 'Endpoint'; LocationName = 'Cafetaria'; LocationId = 'd6306b46-e714-434c-8991-d98f2c0c96b7'
                    DataPath = '%ProgramData%\PSBar\data'; Categories = @('Bier', 'Wijn')
                }) -WrittenUtc ([DateTime]::new(2026, 12, 11, 8, 0, 0, [DateTimeKind]::Utc))
        }
        $later | Should -Not -Be $script:configText

        $hashes = InModuleScope PSBar -Parameters @{ Later = $later; Lf = ($script:configText -replace "`r`n", "`n") } {
            param ($Later, $Lf)
            Get-PSBarConfigurationHash -Text $Later
            Get-PSBarConfigurationHash -Text ($Lf + "`n`n")
        }
        $hashes | Should -Be @($script:configHash, $script:configHash)
    }

    It 'gives another hash when a value changes' {
        $other = InModuleScope PSBar -Parameters @{ Text = ($script:configText -replace 'Cafetaria', 'Afdelingsbar') } { param ($Text) Get-PSBarConfigurationHash -Text $Text }
        $other | Should -Not -Be $script:configHash
    }
}

Describe 'Resource ModuleVersion' {
    It 'reads the highest installed version, and accepts it when it is the version of the central host' {
        Mock -CommandName Get-Module -ParameterFilter { $Name -eq 'PSBar' } -MockWith {
            [PSCustomObject]@{ Version = [version]'1.0.0' }
            [PSCustomObject]@{ Version = [version]'1.1.0' }
        }
        $desired = New-TestDesired

        $actual = Invoke-ResourcePart -Resource ModuleVersion -Part Get -ArgumentList $desired

        $actual.Version | Should -Be '1.1.0'
        $actual.AllVersions | Should -Be @('1.1.0', '1.0.0')
        Invoke-ResourcePart -Resource ModuleVersion -Part Test -ArgumentList $desired, $actual | Should -BeTrue
    }

    It 'gives drift for an older version, a newer version and no PSBar at all' {
        $desired = New-TestDesired
        foreach ($version in '1.0.0', '1.2.0') {
            $actual = [PSCustomObject]@{ Version = $version; AllVersions = @($version) }
            Invoke-ResourcePart -Resource ModuleVersion -Part Test -ArgumentList $desired, $actual | Should -BeFalse -Because "$version is not 1.1.0"
        }

        Mock -CommandName Get-Module -ParameterFilter { $Name -eq 'PSBar' } -MockWith { }
        $actual = Invoke-ResourcePart -Resource ModuleVersion -Part Get -ArgumentList $desired
        $actual.Version | Should -BeNullOrEmpty
        Invoke-ResourcePart -Resource ModuleVersion -Part Test -ArgumentList $desired, $actual | Should -BeFalse
    }

    It 'corrects with Install-PSBar -Force for that host, on the central host' {
        Mock -CommandName Install-PSBar -MockWith { [PSCustomObject]@{ HostName = 'PSBAR-CAFE'; Status = 'Upgraded'; Message = '' } }

        Invoke-ResourcePart -Resource ModuleVersion -Part Set -ArgumentList (New-TestDesired)

        Should -Invoke -CommandName Install-PSBar -Times 1 -Exactly -ParameterFilter { ($ComputerName -eq 'PSBAR-CAFE') -and $Force }
    }

    It 'fails when Install-PSBar reports the host as Failed, which it does without an error' {
        Mock -CommandName Install-PSBar -MockWith { [PSCustomObject]@{ HostName = 'PSBAR-CAFE'; Status = 'Failed'; Message = 'Copying failed.' } }

        { Invoke-ResourcePart -Resource ModuleVersion -Part Set -ArgumentList (New-TestDesired) } | Should -Throw -ExpectedMessage '*PSBAR-CAFE: Failed. Copying failed.*'
    }

    It 'describes the versions for a report' {
        $report = Invoke-ResourcePart -Resource ModuleVersion -Part Report -ArgumentList (New-TestDesired), ([PSCustomObject]@{ Version = '1.0.0' })

        $report.Expected | Should -Be 'PSBar 1.1.0'
        $report.Actual | Should -Be 'PSBar 1.0.0'
    }
}

Describe 'Resource Configuration' {
    BeforeEach {
        $env:ProgramData = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
        $configFolder = Join-Path -Path $env:ProgramData -ChildPath 'PSBar'
        $configFile = Join-Path -Path $configFolder -ChildPath 'PSBar.config.psd1'
        $null = New-Item -Path $configFolder -ItemType Directory -Force
    }

    It 'gives drift when the file is missing' {
        $actual = Invoke-ResourcePart -Resource Configuration -Part Get -ArgumentList (New-TestDesired)

        $actual.Exists | Should -BeFalse
        $actual.Hash | Should -BeNullOrEmpty
        Invoke-ResourcePart -Resource Configuration -Part Test -ArgumentList (New-TestDesired), $actual | Should -BeFalse
    }

    It 'accepts the file that Install-PSBar wrote at another time: the same hash as Get-PSBarConfigurationHash' {
        $written = InModuleScope PSBar {
            ConvertTo-PSBarEndpointConfigText -Config ([ordered]@{
                    HostRole = 'Endpoint'; LocationName = 'Cafetaria'; LocationId = 'd6306b46-e714-434c-8991-d98f2c0c96b7'
                    DataPath = '%ProgramData%\PSBar\data'; Categories = @('Bier', 'Wijn')
                }) -WrittenUtc ([DateTime]::new(2026, 12, 5, 14, 0, 0, [DateTimeKind]::Utc))
        }
        # As Install-PSBar writes it.
        Set-Content -Path $configFile -Value $written -Encoding UTF8

        $actual = Invoke-ResourcePart -Resource Configuration -Part Get -ArgumentList (New-TestDesired)

        $actual.Exists | Should -BeTrue
        $actual.Hash | Should -Be $script:configHash
        Invoke-ResourcePart -Resource Configuration -Part Test -ArgumentList (New-TestDesired), $actual | Should -BeTrue
    }

    It 'gives drift when a value in the file was changed by hand' {
        Set-Content -Path $configFile -Value ($script:configText -replace "'Wijn'", "'Wijn', 'Cocktails'") -Encoding UTF8

        $actual = Invoke-ResourcePart -Resource Configuration -Part Get -ArgumentList (New-TestDesired)

        Invoke-ResourcePart -Resource Configuration -Part Test -ArgumentList (New-TestDesired), $actual | Should -BeFalse
    }

    It 'writes the desired file, keeps the old one as .bak, and leaves no temporary file' {
        Set-Content -Path $configFile -Value '@{ HostRole = ''Endpoint'' }' -Encoding UTF8

        Invoke-ResourcePart -Resource Configuration -Part Set -ArgumentList (New-TestDesired)

        Get-Content -Path "$configFile.bak" -Raw | Should -BeLike "*HostRole = 'Endpoint'*"
        Test-Path -Path "$configFile.tmp" | Should -BeFalse
        $actual = Invoke-ResourcePart -Resource Configuration -Part Get -ArgumentList (New-TestDesired)
        Invoke-ResourcePart -Resource Configuration -Part Test -ArgumentList (New-TestDesired), $actual | Should -BeTrue
    }

    It 'leaves the file alone when the new text does not read back as a data file' {
        Set-Content -Path $configFile -Value $script:configText -Encoding UTF8
        $desired = New-TestDesired
        $desired.ConfigurationText = '@{ HostRole = '

        { Invoke-ResourcePart -Resource Configuration -Part Set -ArgumentList $desired } | Should -Throw

        (Get-Content -Path $configFile -Raw) | Should -Match "LocationName\s+= 'Cafetaria'"
        Test-Path -Path "$configFile.tmp" | Should -BeFalse
    }
}

Describe 'Resource MaintenanceTask' {
    BeforeEach {
        $script:task = [PSCustomObject]@{ State = 'Ready'; Triggers = @([PSCustomObject]@{ StartBoundary = '2026-12-01T03:30:00' }) }
        Mock -CommandName Get-ScheduledTask -MockWith { $script:task }
    }

    It 'accepts an enabled task that starts at the desired time' {
        $actual = Invoke-ResourcePart -Resource MaintenanceTask -Part Get -ArgumentList (New-TestDesired)

        $actual.Exists | Should -BeTrue
        $actual.Enabled | Should -BeTrue
        $actual.Time | Should -Be '03:30'
        Invoke-ResourcePart -Resource MaintenanceTask -Part Test -ArgumentList (New-TestDesired), $actual | Should -BeTrue
        Should -Invoke -CommandName Get-ScheduledTask -ParameterFilter { ($TaskPath -eq '\PSBar\') -and ($TaskName -eq 'PSBar Maintenance') }
    }

    It 'gives drift for a disabled task, another time and a missing task' {
        $script:task.State = 'Disabled'
        $actual = Invoke-ResourcePart -Resource MaintenanceTask -Part Get -ArgumentList (New-TestDesired)
        $actual.Enabled | Should -BeFalse
        Invoke-ResourcePart -Resource MaintenanceTask -Part Test -ArgumentList (New-TestDesired), $actual | Should -BeFalse

        $script:task.State = 'Ready'
        $script:task.Triggers[0].StartBoundary = '2026-12-01T04:30:00'
        $actual = Invoke-ResourcePart -Resource MaintenanceTask -Part Get -ArgumentList (New-TestDesired)
        $actual.Time | Should -Be '04:30'
        Invoke-ResourcePart -Resource MaintenanceTask -Part Test -ArgumentList (New-TestDesired), $actual | Should -BeFalse

        Mock -CommandName Get-ScheduledTask -MockWith { }
        $actual = Invoke-ResourcePart -Resource MaintenanceTask -Part Get -ArgumentList (New-TestDesired)
        $actual.Exists | Should -BeFalse
        Invoke-ResourcePart -Resource MaintenanceTask -Part Test -ArgumentList (New-TestDesired), $actual | Should -BeFalse
    }

    It 'registers the task again with the installed PSBar, and enables it' {
        $script:fake = New-FakePSBar
        Mock -CommandName Import-Module -ParameterFilter { $Name -eq 'PSBar' } -MockWith { $script:fake }
        Mock -CommandName Enable-ScheduledTask -MockWith { }

        Invoke-ResourcePart -Resource MaintenanceTask -Part Set -ArgumentList (New-TestDesired)

        $calls = @(& $script:fake { $script:calls })
        $calls.Count | Should -Be 1
        $calls[0].Command | Should -Be 'Register-PSBarTask'
        $calls[0].Type | Should -Be 'Maintenance'
        $calls[0].Force | Should -BeTrue
        Should -Invoke -CommandName Enable-ScheduledTask -Times 1 -Exactly -ParameterFilter { ($TaskPath -eq '\PSBar\') -and ($TaskName -eq 'PSBar Maintenance') }
    }
}

Describe 'Resource EventLogSource' {
    It 'looks for the source in the Application log, and accepts it when it is there' {
        Mock -CommandName Test-Path -ParameterFilter { $Path -like 'HKLM:*' } -MockWith { $true }

        $actual = Invoke-ResourcePart -Resource EventLogSource -Part Get -ArgumentList (New-TestDesired)

        $actual.Source | Should -Be 'PSBar'
        $actual.Exists | Should -BeTrue
        Invoke-ResourcePart -Resource EventLogSource -Part Test -ArgumentList (New-TestDesired), $actual | Should -BeTrue
        Should -Invoke -CommandName Test-Path -Times 1 -Exactly -ParameterFilter { $Path -eq 'HKLM:\SYSTEM\CurrentControlSet\Services\EventLog\Application\PSBar' }
    }

    It 'gives drift when the source is missing' {
        Mock -CommandName Test-Path -ParameterFilter { $Path -like 'HKLM:*' } -MockWith { $false }

        $actual = Invoke-ResourcePart -Resource EventLogSource -Part Get -ArgumentList (New-TestDesired)

        Invoke-ResourcePart -Resource EventLogSource -Part Test -ArgumentList (New-TestDesired), $actual | Should -BeFalse
    }

    It 'registers the source with the installed PSBar' {
        $script:fake = New-FakePSBar
        Mock -CommandName Import-Module -ParameterFilter { $Name -eq 'PSBar' } -MockWith { $script:fake }

        Invoke-ResourcePart -Resource EventLogSource -Part Set -ArgumentList (New-TestDesired)

        $calls = @(& $script:fake { $script:calls })
        $calls.Count | Should -Be 1
        $calls[0].Command | Should -Be 'Register-PSBarEventSource'
        $calls[0].Source | Should -Be 'PSBar'
    }
}

Describe 'Resource ServiceAccountAccess' {
    BeforeAll {
        # An account that exists on every Windows computer, also in the CI:
        # NETWORK SERVICE (SID S-1-5-20). Its name depends on the language of Windows.
        $serviceSid = 'S-1-5-20'
        $account = (New-Object -TypeName System.Security.Principal.SecurityIdentifier -ArgumentList $serviceSid).Translate([System.Security.Principal.NTAccount]).Value

        # An ACL as Get-Acl returns it for a folder, with one rule for the account.
        function New-TestAcl {
            param ([System.Security.AccessControl.FileSystemRights]$Rights)
            $acl = New-Object -TypeName System.Security.AccessControl.DirectorySecurity
            $rule = New-Object -TypeName System.Security.AccessControl.FileSystemAccessRule -ArgumentList @(
                (New-Object -TypeName System.Security.Principal.SecurityIdentifier -ArgumentList $serviceSid), $Rights,
                [System.Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit',
                [System.Security.AccessControl.PropagationFlags]::None, [System.Security.AccessControl.AccessControlType]::Allow)
            $acl.AddAccessRule($rule)
            $acl
        }
    }

    BeforeEach {
        $env:PSBARTESTDATA = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
        $null = New-Item -Path $env:PSBARTESTDATA -ItemType Directory -Force
        $desired = New-TestDesired
        $desired.ServiceAccount = $account
        $desired.DataPath = '%PSBARTESTDATA%'
        $script:rights = [System.Security.AccessControl.FileSystemRights]::Modify
        Mock -CommandName Get-Acl -MockWith { New-TestAcl -Rights $script:rights }
        Mock -CommandName Get-LocalGroupMember -MockWith { [PSCustomObject]@{ Name = $account; SID = $serviceSid } }
    }

    AfterEach {
        Remove-Item -Path Env:\PSBARTESTDATA -ErrorAction SilentlyContinue
    }

    It 'accepts an account in Remote Management Users with Modify on the data folder' {
        $actual = Invoke-ResourcePart -Resource ServiceAccountAccess -Part Get -ArgumentList $desired

        $actual.Applicable | Should -BeTrue
        $actual.DataPath | Should -Be $env:PSBARTESTDATA
        $actual.IsMember | Should -BeTrue
        $actual.HasModify | Should -BeTrue
        Invoke-ResourcePart -Resource ServiceAccountAccess -Part Test -ArgumentList $desired, $actual | Should -BeTrue
        Should -Invoke -CommandName Get-LocalGroupMember -ParameterFilter { $SID -eq 'S-1-5-32-580' }
    }

    It 'gives drift without the group, with only Read rights, and when the members cannot be read' {
        Mock -CommandName Get-LocalGroupMember -MockWith { [PSCustomObject]@{ Name = 'BAR\someone-else'; SID = 'S-1-5-21-1-2-3-4' } }
        $actual = Invoke-ResourcePart -Resource ServiceAccountAccess -Part Get -ArgumentList $desired
        $actual.IsMember | Should -BeFalse
        Invoke-ResourcePart -Resource ServiceAccountAccess -Part Test -ArgumentList $desired, $actual | Should -BeFalse

        Mock -CommandName Get-LocalGroupMember -MockWith { [PSCustomObject]@{ Name = $account; SID = $serviceSid } }
        $script:rights = [System.Security.AccessControl.FileSystemRights]::ReadAndExecute
        $actual = Invoke-ResourcePart -Resource ServiceAccountAccess -Part Get -ArgumentList $desired
        $actual.HasModify | Should -BeFalse
        Invoke-ResourcePart -Resource ServiceAccountAccess -Part Test -ArgumentList $desired, $actual | Should -BeFalse

        $script:rights = [System.Security.AccessControl.FileSystemRights]::Modify
        Mock -CommandName Get-LocalGroupMember -MockWith { throw 'An unspecified error occurred.' }
        $actual = Invoke-ResourcePart -Resource ServiceAccountAccess -Part Get -ArgumentList $desired
        $actual.IsMember | Should -BeNullOrEmpty
        Invoke-ResourcePart -Resource ServiceAccountAccess -Part Test -ArgumentList $desired, $actual | Should -BeFalse
    }

    It 'has nothing to check or correct without a ServiceAccount' {
        $desired.ServiceAccount = ''
        Mock -CommandName Import-Module -ParameterFilter { $Name -eq 'PSBar' } -MockWith { }

        $actual = Invoke-ResourcePart -Resource ServiceAccountAccess -Part Get -ArgumentList $desired
        Invoke-ResourcePart -Resource ServiceAccountAccess -Part Set -ArgumentList $desired

        $actual.Applicable | Should -BeFalse
        Invoke-ResourcePart -Resource ServiceAccountAccess -Part Test -ArgumentList $desired, $actual | Should -BeTrue
        Should -Invoke -CommandName Get-LocalGroupMember -Times 0 -Exactly
        Should -Invoke -CommandName Import-Module -Times 0 -Exactly
    }

    It 'gives the rights with the installed PSBar, for the expanded data folder' {
        $script:fake = New-FakePSBar
        Mock -CommandName Import-Module -ParameterFilter { $Name -eq 'PSBar' } -MockWith { $script:fake }

        Invoke-ResourcePart -Resource ServiceAccountAccess -Part Set -ArgumentList $desired

        $calls = @(& $script:fake { $script:calls })
        $calls.Count | Should -Be 1
        $calls[0].Command | Should -Be 'Grant-PSBarServiceAccess'
        $calls[0].Account | Should -Be $account
        $calls[0].Path | Should -Be $env:PSBARTESTDATA
        $calls[0].RemoteManagement | Should -BeTrue
    }
}

Describe 'Resource SchemaVersion' {
    BeforeEach {
        $env:PSBARTESTDATA = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
        $null = New-Item -Path $env:PSBARTESTDATA -ItemType Directory -Force
        $database = Join-Path -Path $env:PSBARTESTDATA -ChildPath 'psbar.db'
        $desired = New-TestDesired
        $desired.DataPath = '%PSBARTESTDATA%'
        $script:fake = New-FakePSBar
        Mock -CommandName Import-Module -ParameterFilter { $Name -eq 'PSBar' } -MockWith { $script:fake }
    }

    AfterEach {
        Remove-Item -Path Env:\PSBARTESTDATA -ErrorAction SilentlyContinue
    }

    It 'reads the schema version of the database with the installed PSBar' {
        Set-Content -Path $database -Value ''
        & $script:fake { $script:schema = 6 }

        $actual = Invoke-ResourcePart -Resource SchemaVersion -Part Get -ArgumentList $desired

        $actual.DatabasePath | Should -Be $database
        $actual.DatabaseExists | Should -BeTrue
        $actual.SchemaVersion | Should -Be 6
        Invoke-ResourcePart -Resource SchemaVersion -Part Test -ArgumentList $desired, $actual | Should -BeTrue
        $query = @(& $script:fake { $script:calls })[0]
        $query.DataSource | Should -Be $database
        $query.Query | Should -BeLike '*FROM SchemaVersion*'
    }

    It 'gives drift for an older schema, a missing database and a database that cannot be read' {
        Set-Content -Path $database -Value ''
        & $script:fake { $script:schema = 5 }
        $actual = Invoke-ResourcePart -Resource SchemaVersion -Part Get -ArgumentList $desired
        Invoke-ResourcePart -Resource SchemaVersion -Part Test -ArgumentList $desired, $actual | Should -BeFalse

        Mock -CommandName Import-Module -ParameterFilter { $Name -eq 'PSBar' } -MockWith { throw 'PSBar is not installed.' }
        $actual = Invoke-ResourcePart -Resource SchemaVersion -Part Get -ArgumentList $desired
        $actual.SchemaVersion | Should -BeNullOrEmpty
        $actual.Error | Should -Be 'PSBar is not installed.'
        Invoke-ResourcePart -Resource SchemaVersion -Part Test -ArgumentList $desired, $actual | Should -BeFalse

        Remove-Item -Path $database
        $actual = Invoke-ResourcePart -Resource SchemaVersion -Part Get -ArgumentList $desired
        $actual.DatabaseExists | Should -BeFalse
        Invoke-ResourcePart -Resource SchemaVersion -Part Test -ArgumentList $desired, $actual | Should -BeFalse
    }

    It 'brings the database up to date with Initialize-PSBarDatabase of the installed PSBar' {
        Invoke-ResourcePart -Resource SchemaVersion -Part Set -ArgumentList $desired

        $calls = @(& $script:fake { $script:calls })
        $calls.Count | Should -Be 1
        $calls[0].Command | Should -Be 'Initialize-PSBarDatabase'
        $calls[0].Path | Should -Be $database
    }
}

Describe 'Resource StartMenuShortcut' {
    BeforeEach {
        # A stand-in for the COM object WScript.Shell and the shortcut it opens.
        $link = [PSCustomObject]@{ TargetPath = 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe'; Arguments = '-NoProfile -WindowStyle Hidden -Command "Show-PSBarDashboard"' }
        $shell = [PSCustomObject]@{ Link = $link; Opened = $null }
        Add-Member -InputObject $shell -MemberType ScriptMethod -Name CreateShortcut -Value { param ($path) $this.Opened = $path; $this.Link }
        # Pester 6 does not fall back to the real command when no filter matches:
        # every other New-Object (the PSObject of Get) goes to the real one.
        Mock -CommandName New-Object -MockWith { Microsoft.PowerShell.Utility\New-Object @PesterBoundParameters }
        Mock -CommandName New-Object -ParameterFilter { $ComObject -eq 'WScript.Shell' } -MockWith { $shell }
        Mock -CommandName Test-Path -ParameterFilter { $LiteralPath -like '*Start Menu*' } -MockWith { $true }
    }

    It 'reads the shortcut in the start menu of all users, and accepts the right one' {
        $actual = Invoke-ResourcePart -Resource StartMenuShortcut -Part Get -ArgumentList (New-TestDesired)

        $actual.Exists | Should -BeTrue
        $actual.Program | Should -Be 'powershell.exe'
        $shell.Opened | Should -BeLike '*\Microsoft\Windows\Start Menu\Programs\PSBar Tellen.lnk'
        Invoke-ResourcePart -Resource StartMenuShortcut -Part Test -ArgumentList (New-TestDesired), $actual | Should -BeTrue
    }

    It 'gives drift when the shortcut is missing' {
        Mock -CommandName Test-Path -ParameterFilter { $LiteralPath -like '*Start Menu*' } -MockWith { $false }

        $actual = Invoke-ResourcePart -Resource StartMenuShortcut -Part Get -ArgumentList (New-TestDesired)

        $actual.Exists | Should -BeFalse
        Invoke-ResourcePart -Resource StartMenuShortcut -Part Test -ArgumentList (New-TestDesired), $actual | Should -BeFalse
        (Invoke-ResourcePart -Resource StartMenuShortcut -Part Report -ArgumentList (New-TestDesired), $actual).Actual | Should -Be 'missing'
    }

    It 'gives drift when the arguments were changed' {
        $link.Arguments = '-NoProfile -Command "Show-PSBarDashboard"'

        $actual = Invoke-ResourcePart -Resource StartMenuShortcut -Part Get -ArgumentList (New-TestDesired)

        Invoke-ResourcePart -Resource StartMenuShortcut -Part Test -ArgumentList (New-TestDesired), $actual | Should -BeFalse
    }

    It 'makes the shortcut again with the installed PSBar' {
        $script:fake = New-FakePSBar
        Mock -CommandName Import-Module -ParameterFilter { $Name -eq 'PSBar' } -MockWith { $script:fake }

        Invoke-ResourcePart -Resource StartMenuShortcut -Part Set -ArgumentList (New-TestDesired)

        $calls = @(& $script:fake { $script:calls })
        $calls.Count | Should -Be 1
        $calls[0].Command | Should -Be 'Set-PSBarStartMenuShortcut'
        $calls[0].Name | Should -Be 'PSBar Tellen'
        $calls[0].Arguments | Should -Be '-NoProfile -WindowStyle Hidden -Command "Show-PSBarDashboard"'
    }
}

Describe 'Resource RoleGroupAccess' {
    BeforeEach {
        # NETWORK SERVICE (S-1-5-20) exists on every Windows computer, also in the CI;
        # its name depends on the language of Windows, so it is looked up.
        $group = (New-Object -TypeName System.Security.Principal.SecurityIdentifier -ArgumentList 'S-1-5-20').Translate([System.Security.Principal.NTAccount]).Value
        $root = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
        $data = Join-Path -Path $root -ChildPath 'data'
        $logs = Join-Path -Path $root -ChildPath 'logs'
        $null = New-Item -Path $data, $logs -ItemType Directory -Force
        $desired = New-TestDesired
        $desired.DataPath   = $data
        $desired.LogPath    = $logs
        $desired.RoleGroups = @($group)

        function Add-TestModifyRule {
            param ([string]$Folder)
            $acl = Get-Acl -LiteralPath $Folder
            $rule = New-Object -TypeName System.Security.AccessControl.FileSystemAccessRule -ArgumentList @(
                (New-Object -TypeName System.Security.Principal.SecurityIdentifier -ArgumentList 'S-1-5-20'),
                [System.Security.AccessControl.FileSystemRights]::Modify,
                [System.Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit',
                [System.Security.AccessControl.PropagationFlags]::None, [System.Security.AccessControl.AccessControlType]::Allow)
            $acl.AddAccessRule($rule)
            Set-Acl -LiteralPath $Folder -AclObject $acl
        }
    }

    It 'gives drift when a role group may not change the data or log folder' {
        Add-TestModifyRule -Folder $data

        $actual = Invoke-ResourcePart -Resource RoleGroupAccess -Part Get -ArgumentList $desired

        @($actual.Missing) | Should -Be @("$group on $logs")
        Invoke-ResourcePart -Resource RoleGroupAccess -Part Test -ArgumentList $desired, $actual | Should -BeFalse
        (Invoke-ResourcePart -Resource RoleGroupAccess -Part Report -ArgumentList $desired, $actual).Actual | Should -BeLike "missing: *$logs"
    }

    It 'accepts the folders when every role group has Modify, inherited by subfolders and files' {
        Add-TestModifyRule -Folder $data
        Add-TestModifyRule -Folder $logs

        $actual = Invoke-ResourcePart -Resource RoleGroupAccess -Part Get -ArgumentList $desired

        @($actual.Missing).Count | Should -Be 0
        Invoke-ResourcePart -Resource RoleGroupAccess -Part Test -ArgumentList $desired, $actual | Should -BeTrue
    }

    It 'reports a group that does not exist' {
        $desired.RoleGroups = @('PSBARTEST\does-not-exist-4711')

        $actual = Invoke-ResourcePart -Resource RoleGroupAccess -Part Get -ArgumentList $desired

        @($actual.Missing) | Should -Be @('PSBARTEST\does-not-exist-4711 (not found)')
    }

    It 'gives the rights with the installed PSBar, on the expanded folders' {
        $script:fake = New-FakePSBar
        Mock -CommandName Import-Module -ParameterFilter { $Name -eq 'PSBar' } -MockWith { $script:fake }
        $desired.DataPath = '%ProgramData%\PSBar\data'

        Invoke-ResourcePart -Resource RoleGroupAccess -Part Set -ArgumentList $desired

        $calls = @(& $script:fake { $script:calls })
        $calls.Count | Should -Be 1
        $calls[0].Command | Should -Be 'Grant-PSBarRoleAccess'
        @($calls[0].Path) | Should -Be @((Join-Path -Path $env:ProgramData -ChildPath 'PSBar\data'), $logs)
    }
}
