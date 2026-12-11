BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

    $savedProgramData = $env:ProgramData
    $today    = (Get-Date).DayOfWeek.ToString()
    $notToday = @([Enum]::GetNames([DayOfWeek]) | Where-Object { $_ -ne $today })

    # The result of Sync-PSBarData for one bar location.
    function New-SyncResult {
        param ([string]$HostName, [string]$Status = 'Synced', [int]$RowsRejected = 0, [string]$Message = 'Pulled 1 count(s).')
        [PSCustomObject]@{
            PSTypeName = 'PSBar.SyncResult'; HostName = $HostName; Status = $Status; CountsPulled = 1; DeliveriesPulled = 0
            RowsRejected = $RowsRejected; ClockSkewSeconds = 0.4; DurationSeconds = 3.2; Message = $Message
        }
    }
}

AfterAll {
    $env:ProgramData = $savedProgramData
}

Describe 'Invoke-PSBarScheduledRun' {
    BeforeEach {
        $env:ProgramData = Join-Path -Path $TestDrive -ChildPath ('ProgramData-' + [guid]::NewGuid().ToString('N'))
        $null = New-Item -Path $env:ProgramData -ItemType Directory
        $runsFolder = Join-Path -Path $env:ProgramData -ChildPath 'PSBar\runs'
        $global:LASTEXITCODE = $null

        Mock -ModuleName PSBar -CommandName Assert-PSBarHostRole -MockWith { }
        Mock -ModuleName PSBar -CommandName Assert-PSBarPermission -MockWith { }
        Mock -ModuleName PSBar -CommandName Write-PSBarLog -MockWith { }
        # No proposal day by default.
        $proposalDays = $notToday
        Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith {
            @{
                HostRole = 'Central'; ProposalDays = $proposalDays; Mail = @{ To = 'bestellingen@bar.lab'; From = 'psbar@bar.lab' }
                ThrottleLimit = 5
                Endpoints = @(@{ HostName = 'PSBAR-CAFE'; LocationName = 'Cafetaria' }, @{ HostName = 'PSBAR-AFD1'; LocationName = 'Afdelingsbar' })
            }
        }
        Mock -ModuleName PSBar -CommandName Sync-PSBarData -MockWith {
            New-SyncResult -HostName 'PSBAR-CAFE'
            New-SyncResult -HostName 'PSBAR-AFD1' -Status 'NothingToSync' -Message 'Nothing to synchronize.'
        }
        # Version 1.1.0: the step Factors. No activities to learn from.
        Mock -ModuleName PSBar -CommandName Update-PSBarActivityFactor -MockWith { }
        # Version 1.2.0: the step Drift. Every bar location is in its desired state.
        Mock -ModuleName PSBar -CommandName Get-PSBarDrift -MockWith {
            foreach ($computer in $HostName) {
                [PSCustomObject]@{ PSTypeName = 'PSBar.Drift'; HostName = $computer; Reachable = $true; InDesiredState = $true; Resource = $null; Severity = $null; Expected = $null; Actual = $null; Message = '' }
            }
        }
        Mock -ModuleName PSBar -CommandName Get-PSBarStock -MockWith {
            [PSCustomObject]@{ Location = 'Cafetaria'; Product = 'Kroonpils 25cl'; CurrentStock = 20; MinStock = 96; BelowMinimum = $true }
            [PSCustomObject]@{ Location = 'Afdelingsbar'; Product = 'Bronwater Plat 50cl'; CurrentStock = 10; MinStock = 48; BelowMinimum = $true }
        }
        Mock -ModuleName PSBar -CommandName Get-PSBarOrderProposal -MockWith {
            [PSCustomObject]@{ PSTypeName = 'PSBar.OrderLine'; Location = 'Cafetaria'; Supplier = 'Drankenhandel De Kroon'; Product = 'Kroonpils 25cl'; Packs = 4; OrderQuantity = 96 }
        }
        # A real file: the mock of Send-PSBarMail keeps the check that every attachment exists.
        Mock -ModuleName PSBar -CommandName Export-PSBarOrderProposal -MockWith {
            $file = Join-Path -Path $TestDrive -ChildPath "bestelvoorstel-$Format.xlsx"
            Set-Content -Path $file -Value 'test'
            Get-Item -Path $file
        }
        Mock -ModuleName PSBar -CommandName Send-PSBarMail -MockWith {
            [PSCustomObject]@{ PSTypeName = 'PSBar.MailResult'; To = ($To -join ', '); Subject = $Subject; DeliveryMethod = 'PickupDirectory'; Path = 'C:\mail\x.eml' }
        }
    }

    It 'runs every step in order and returns Success with exit code 0' {
        $result = Invoke-PSBarScheduledRun

        $result.PSObject.TypeNames | Should -Contain 'PSBar.ScheduledRunResult'
        $result.Status | Should -Be 'Success'
        $result.ExitCode | Should -Be 0
        $LASTEXITCODE | Should -Be 0
        ($result.Steps | ForEach-Object { $_.Name }) -join ',' | Should -Be 'Sync,Factors,Drift,BelowMinimum,Proposal,Report,RunLog'
        $result.StartedUtc | Should -Match '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$'
        $result.DurationSeconds | Should -BeGreaterOrEqual 0
    }

    It 'gives a Warning, not Failed, when the activity factors cannot be learned (version 1.1.0)' {
        Mock -ModuleName PSBar -CommandName Update-PSBarActivityFactor -MockWith { throw 'no such table: Activity' }

        $result = Invoke-PSBarScheduledRun

        ($result.Steps | Where-Object { $_.Name -eq 'Factors' }).Status | Should -Be 'Warning'
        ($result.Steps | Where-Object { $_.Name -eq 'Factors' }).Message | Should -BeLike '*no such table*'
        ($result.Steps | Where-Object { $_.Name -eq 'BelowMinimum' }).Status | Should -Be 'Success'
        $result.Status | Should -Be 'CompletedWithWarnings'
    }

    It 'puts the drift in the report with a Warning, and the resources that could not be checked (version 1.2.0)' {
        Mock -ModuleName PSBar -CommandName Get-PSBarDrift -MockWith {
            [PSCustomObject]@{ PSTypeName = 'PSBar.Drift'; HostName = 'PSBAR-CAFE'; Reachable = $true; InDesiredState = $false; Resource = 'EventLogSource'; Severity = 'Warning'; Expected = 'event source PSBar in the Application log'; Actual = 'missing'; Message = '' }
            [PSCustomObject]@{ PSTypeName = 'PSBar.Drift'; HostName = 'PSBAR-AFD1'; Reachable = $true; InDesiredState = $null; Resource = 'MaintenanceTask'; Severity = 'Warning'; Expected = 'enabled'; Actual = 'unknown'; Message = 'BAR\svc-psbar has no administrator rights and cannot read the task.' }
        }

        $result = Invoke-PSBarScheduledRun

        $step = $result.Steps | Where-Object { $_.Name -eq 'Drift' }
        $step.Status | Should -Be 'Warning'
        $step.Message | Should -Be '1 drift(s) at 1 bar location(s), 1 resource(s) not checked.'
        Should -Invoke -ModuleName PSBar -CommandName Get-PSBarDrift -Times 1 -Exactly -ParameterFilter { (@($HostName) -join ',') -eq 'PSBAR-CAFE,PSBAR-AFD1' }
        Should -Invoke -ModuleName PSBar -CommandName Send-PSBarMail -Times 1 -Exactly -ParameterFilter {
            ($HtmlBody -like '*<h2>Drift</h2>*PSBAR-CAFE*EventLogSource*missing*Repair-PSBarEndpoint*') -or
            ($HtmlBody -like '*<h2>Drift</h2>*Repair-PSBarEndpoint*PSBAR-CAFE*EventLogSource*missing*')
        }
        Should -Invoke -ModuleName PSBar -CommandName Send-PSBarMail -Times 1 -Exactly -ParameterFilter { $HtmlBody -like '*Not checked:*PSBAR-AFD1 MaintenanceTask*' }
        $result.Status | Should -Be 'CompletedWithWarnings'
    }

    It 'says in the report that every bar location is in its desired state' {
        $result = Invoke-PSBarScheduledRun

        ($result.Steps | Where-Object { $_.Name -eq 'Drift' }).Status | Should -Be 'Success'
        Should -Invoke -ModuleName PSBar -CommandName Send-PSBarMail -Times 1 -Exactly -ParameterFilter { $HtmlBody -like '*<h2>Drift</h2>*in its desired state*' }
    }

    It 'still sends the report when the sync fails, and gives Failed with exit code 2' {
        Mock -ModuleName PSBar -CommandName Sync-PSBarData -MockWith { throw 'The central database is locked.' }

        $result = Invoke-PSBarScheduledRun

        ($result.Steps | Where-Object { $_.Name -eq 'Sync' }).Status | Should -Be 'Failed'
        ($result.Steps | Where-Object { $_.Name -eq 'BelowMinimum' }).Status | Should -Be 'Success'
        ($result.Steps | Where-Object { $_.Name -eq 'Report' }).Status | Should -Be 'Success'
        Should -Invoke -ModuleName PSBar -CommandName Send-PSBarMail -Times 1 -Exactly -ParameterFilter {
            ($HtmlBody -like '*Needs attention*Sync: Failed*database is locked*') -and ($HtmlBody -like '*The synchronization failed*') -and
            ($Subject -like '*- Failed')
        }
        $result.Status | Should -Be 'Failed'
        $result.ExitCode | Should -Be 2
        $LASTEXITCODE | Should -Be 2
    }

    It 'makes no order proposal on a day that is not in ProposalDays' {
        $result = Invoke-PSBarScheduledRun

        ($result.Steps | Where-Object { $_.Name -eq 'Proposal' }).Status | Should -Be 'Skipped'
        Should -Invoke -ModuleName PSBar -CommandName Get-PSBarOrderProposal -Times 0 -Exactly
        Should -Invoke -ModuleName PSBar -CommandName Export-PSBarOrderProposal -Times 0 -Exactly
        Should -Invoke -ModuleName PSBar -CommandName Send-PSBarMail -Times 1 -Exactly -ParameterFilter { @($Attachment | Where-Object { $_ }).Count -eq 0 }
    }

    It 'makes the proposal on a proposal day, exports it to Excel and attaches it to the report' {
        $proposalDays = @($today)

        $result = Invoke-PSBarScheduledRun

        ($result.Steps | Where-Object { $_.Name -eq 'Proposal' }).Status | Should -Be 'Success'
        Should -Invoke -ModuleName PSBar -CommandName Get-PSBarOrderProposal -Times 1 -Exactly
        Should -Invoke -ModuleName PSBar -CommandName Export-PSBarOrderProposal -Times 1 -Exactly -ParameterFilter { ($Format -eq 'Excel') -and $Force }
        Should -Invoke -ModuleName PSBar -CommandName Send-PSBarMail -Times 1 -Exactly -ParameterFilter {
            (@($Attachment | Where-Object { $_ -like '*bestelvoorstel-Excel.xlsx' }).Count -eq 1) -and ($HtmlBody -like '*proposal is attached*')
        }
    }

    It 'falls back to CSV with a warning when ImportExcel is missing' {
        $proposalDays = @($today)
        Mock -ModuleName PSBar -CommandName Export-PSBarOrderProposal -ParameterFilter { $Format -eq 'Excel' } -MockWith {
            throw 'The module ImportExcel is needed for -Format Excel, but it is not installed.'
        }

        $result = Invoke-PSBarScheduledRun

        ($result.Steps | Where-Object { $_.Name -eq 'Proposal' }).Status | Should -Be 'Warning'
        Should -Invoke -ModuleName PSBar -CommandName Export-PSBarOrderProposal -Times 1 -Exactly -ParameterFilter { $Format -eq 'Csv' }
        $result.Status | Should -Be 'CompletedWithWarnings'
    }

    It 'puts the unreachable bar locations in the report, and gives CompletedWithWarnings with exit code 1' {
        Mock -ModuleName PSBar -CommandName Sync-PSBarData -MockWith {
            New-SyncResult -HostName 'PSBAR-CAFE'
            New-SyncResult -HostName 'PSBAR-AFD1' -Status 'Unreachable' -Message 'Could not open a session: WinRM cannot complete the operation.'
        }

        $result = Invoke-PSBarScheduledRun

        Should -Invoke -ModuleName PSBar -CommandName Send-PSBarMail -Times 1 -Exactly -ParameterFilter {
            $HtmlBody -like '*<h2>Unreachable bar locations</h2>*<li>PSBAR-AFD1: Could not open a session*'
        }
        $result.Status | Should -Be 'CompletedWithWarnings'
        $result.ExitCode | Should -Be 1
        $LASTEXITCODE | Should -Be 1
    }

    It 'puts the rejected rows and the products below the minimum per location in the report' {
        Mock -ModuleName PSBar -CommandName Sync-PSBarData -MockWith {
            New-SyncResult -HostName 'PSBAR-CAFE' -Status 'PartiallySynced' -RowsRejected 2 -Message '2 row(s) were rejected: unknown product.'
        }

        $null = Invoke-PSBarScheduledRun

        Should -Invoke -ModuleName PSBar -CommandName Send-PSBarMail -Times 1 -Exactly -ParameterFilter {
            ($HtmlBody -like '*<h2>Rejected rows</h2>*PSBAR-CAFE: 2 row(s)*unknown product*') -and
            ($HtmlBody -like '*<h3>Afdelingsbar</h3>*Bronwater Plat 50cl*<h3>Cafetaria</h3>*Kroonpils 25cl*')
        }
    }

    It 'writes last-run.json and a dated copy, also when steps fail' {
        Mock -ModuleName PSBar -CommandName Sync-PSBarData -MockWith { throw 'The central database is locked.' }
        Mock -ModuleName PSBar -CommandName Send-PSBarMail -MockWith { throw 'The SMTP server cannot be reached.' }

        $result = Invoke-PSBarScheduledRun

        $lastRun = Join-Path -Path $runsFolder -ChildPath 'last-run.json'
        Test-Path -Path $lastRun | Should -BeTrue
        @(Get-ChildItem -Path $runsFolder -Filter 'run-*.json').Count | Should -Be 1
        $saved = Get-Content -Path $lastRun -Raw | ConvertFrom-Json
        $saved.Status | Should -Be 'Failed'
        ($saved.Steps | Where-Object { $_.Name -eq 'Report' }).Message | Should -BeLike '*SMTP server cannot be reached*'
        ($result.Steps | Where-Object { $_.Name -eq 'RunLog' }).Status | Should -Be 'Success'
        $result.ExitCode | Should -Be 2
    }

    It 'keeps only the newest 30 dated copies' {
        $null = New-Item -Path $runsFolder -ItemType Directory -Force
        for ($i = 1; $i -le 35; $i++) {
            Set-Content -Path (Join-Path -Path $runsFolder -ChildPath ('run-2025{0:0000}-023000.json' -f $i)) -Value '{}'
        }

        $null = Invoke-PSBarScheduledRun

        @(Get-ChildItem -Path $runsFolder -Filter 'run-*.json').Count | Should -Be 30
        # The newest copy is the one of this run.
        (Get-ChildItem -Path $runsFolder -Filter 'run-*.json' | Sort-Object -Property Name -Descending | Select-Object -First 1).Name |
            Should -BeLike ('run-{0}*' -f [DateTime]::UtcNow.ToString('yyyyMMdd'))
    }

    It 'records a failed report without Mail.To, and still writes the JSON' {
        Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith { @{ HostRole = 'Central'; ProposalDays = @(); Mail = @{ From = 'psbar@bar.lab' } } }

        $result = Invoke-PSBarScheduledRun

        ($result.Steps | Where-Object { $_.Name -eq 'Report' }).Message | Should -BeLike '*Mail.To is not set*'
        Should -Invoke -ModuleName PSBar -CommandName Send-PSBarMail -Times 0 -Exactly
        Test-Path -Path (Join-Path -Path $runsFolder -ChildPath 'last-run.json') | Should -BeTrue
    }

    It 'refuses without the Manager role' {
        Mock -ModuleName PSBar -CommandName Assert-PSBarPermission -MockWith { throw 'Access denied: Invoke-PSBarScheduledRun needs the PSBar role Manager.' }

        { Invoke-PSBarScheduledRun } | Should -Throw -ExpectedMessage '*Manager*'
        Should -Invoke -ModuleName PSBar -CommandName Sync-PSBarData -Times 0 -Exactly
    }
}
