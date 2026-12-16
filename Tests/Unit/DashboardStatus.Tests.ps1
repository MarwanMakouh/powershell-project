BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

    # A result of Test-PSBarEndpoint (only what the tab reads).
    function New-StatusResult {
        param ([string]$HostName = 'PSBAR-CAFE', [string]$Status = 'Healthy', [string[]]$Issues = @(), [switch]$WithoutDrift)
        $result = [ordered]@{
            PSTypeName = 'PSBar.EndpointStatus'; HostName = $HostName; Status = $Status; InstalledVersion = '1.4.0'
            LastSyncUtc = '2026-12-14T09:30:00Z'; Issues = $Issues
        }
        if (-not $WithoutDrift) { $result['DriftCount'] = 0 }
        [PSCustomObject]$result
    }
}

Describe 'Get-PSBarStatusColor' {
    It 'gives <Expected> for <Status>' -ForEach @(
        @{ Status = 'Healthy'; Expected = 'Success' }
        @{ Status = 'Warning'; Expected = 'Warning' }
        @{ Status = 'Unreachable'; Expected = 'Danger' }
        @{ Status = 'healthy'; Expected = 'Success' }
        @{ Status = 'Unknown'; Expected = '' }
        @{ Status = ''; Expected = '' }
    ) {
        InModuleScope PSBar -Parameters @{ Status = $Status } { Get-PSBarStatusColor -Status $Status } | Should -Be $Expected
    }

    It 'gives names of colours of the theme' {
        $known = @((InModuleScope PSBar { Get-PSBarUiTheme }).Colors.Keys)
        foreach ($status in 'Healthy', 'Warning', 'Unreachable') {
            $name = InModuleScope PSBar -Parameters @{ Status = $status } { Get-PSBarStatusColor -Status $Status }
            $known | Should -Contain $name -Because "$status gives $name"
        }
    }
}

Describe 'Get-PSBarStatusCard' {
    It 'puts Unreachable first, then Warning, then Healthy, each by name' {
        $results = @(
            (New-StatusResult -HostName 'PSBAR-B' -Status 'Healthy'),
            (New-StatusResult -HostName 'PSBAR-A' -Status 'Healthy'),
            (New-StatusResult -HostName 'PSBAR-W' -Status 'Warning'),
            (New-StatusResult -HostName 'PSBAR-U' -Status 'Unreachable')
        )
        $cards = @(InModuleScope PSBar -Parameters @{ Result = $results } { Get-PSBarStatusCard -Result $Result })
        @($cards | ForEach-Object { $_.HostName }) -join ',' | Should -Be 'PSBAR-U,PSBAR-W,PSBAR-A,PSBAR-B'
        @($cards | ForEach-Object { $_.Tone }) -join ',' | Should -Be 'Danger,Warning,Normal,Normal'
    }

    It 'describes the kind of host, the version, the drift and the message' {
        $central = New-StatusResult -HostName 'PSBAR-CENTRAL' -Status 'Healthy'
        $central | Add-Member -NotePropertyName HostRole -NotePropertyValue 'Central'
        $gone = New-StatusResult -HostName 'PSBAR-AFD1' -Status 'Unreachable' -Issues 'WinRM cannot complete the operation.'
        $gone.InstalledVersion = ''
        $gone.LastSyncUtc = $null
        $old = New-StatusResult -HostName 'PSBAR-OLD' -Status 'Warning' -WithoutDrift

        $cards = @(InModuleScope PSBar -Parameters @{ Result = @($central, $gone, $old) } { Get-PSBarStatusCard -Result $Result })

        $cards[0].HostName | Should -Be 'PSBAR-AFD1'
        $cards[0].Kind | Should -Be 'Verbruikspunt - Unreachable'
        $cards[0].Version | Should -Be '?'
        $cards[0].LastSync | Should -Be '-'
        $cards[0].Drift | Should -Be '?'
        $cards[0].Message | Should -Be 'WinRM cannot complete the operation.'
        $cards[1].Drift | Should -Be '-'
        $cards[2].Kind | Should -Be 'Centrale host - Healthy'
        $cards[2].Drift | Should -Be '0'
        $cards[2].Message | Should -Be 'Alles in orde.'
    }

    It 'leaves out the Healthy hosts with -ProblemsOnly' {
        $results = @((New-StatusResult -HostName 'PSBAR-A' -Status 'Healthy'), (New-StatusResult -HostName 'PSBAR-W' -Status 'warning'))
        $cards = @(InModuleScope PSBar -Parameters @{ Result = $results } { Get-PSBarStatusCard -Result $Result -ProblemsOnly })
        $cards.Count | Should -Be 1
        $cards[0].HostName | Should -Be 'PSBAR-W'
    }

    It 'gives nothing for no results' {
        @(InModuleScope PSBar { Get-PSBarStatusCard -Result @() }).Count | Should -Be 0
    }
}

Describe 'Format-PSBarUiSyncSummary' {
    It 'gives one line per bar location, with the counts or the message' {
        $results = @(
            [PSCustomObject]@{ HostName = 'PSBAR-CAFE'; Status = 'Synced'; CountsPulled = 3; DeliveriesPulled = 1; RowsRejected = 0; Message = '' },
            [PSCustomObject]@{ HostName = 'PSBAR-AFD1'; Status = 'Unreachable'; CountsPulled = 0; DeliveriesPulled = 0; RowsRejected = 0; Message = 'WinRM cannot complete the operation.' }
        )

        $text = InModuleScope PSBar -Parameters @{ Results = $results } { Format-PSBarUiSyncSummary -Result $Results }

        @($text -split '\r?\n') | Should -Be @(
            'PSBAR-CAFE: Synced, 3 telling(en), 1 levering(en)',
            'PSBAR-AFD1: Unreachable - WinRM cannot complete the operation.'
        )
    }

    It 'mentions rejected rows' {
        $results = @([PSCustomObject]@{ HostName = 'PSBAR-CAFE'; Status = 'Synced'; CountsPulled = 2; DeliveriesPulled = 0; RowsRejected = 1; Message = '' })

        InModuleScope PSBar -Parameters @{ Results = $results } { Format-PSBarUiSyncSummary -Result $Results } | Should -BeLike '*1 regel(s) geweigerd'
    }

    It 'says so when there is no result' {
        InModuleScope PSBar { Format-PSBarUiSyncSummary -Result @() } | Should -Be 'Geen verbruikspunten gesynchroniseerd.'
    }
}

Describe 'Synchroniseren nu' {
    BeforeEach {
        $captured = @{ OnComplete = $null; Context = $null; ScriptBlock = $null }
        Mock -ModuleName PSBar -CommandName Invoke-PSBarUiBackground -MockWith {
            $captured.OnComplete = $OnComplete; $captured.Context = $Context; $captured.ScriptBlock = $ScriptBlock
        }
        Mock -ModuleName PSBar -CommandName Show-PSBarUiMessage -MockWith { }
        Mock -ModuleName PSBar -CommandName Show-PSBarUiError -MockWith { }
        Mock -ModuleName PSBar -CommandName Import-PSBarStatusGrid -MockWith { }
        $form  = [PSCustomObject]@{ UseWaitCursor = $false; Tag = @{} }
        $state = @{ Form = $form; Busy = $false; SyncButton = [PSCustomObject]@{ Enabled = $true } }
    }

    It 'runs Sync-PSBarData in the background, then shows a summary per bar location and reads the status again' {
        InModuleScope PSBar -Parameters @{ State = $state } { Invoke-PSBarUiSync -State $State }

        $state.Busy | Should -BeTrue
        "$($captured.ScriptBlock)" | Should -BeLike '*Sync-PSBarData*'
        $results = @(
            [PSCustomObject]@{ HostName = 'PSBAR-CAFE'; Status = 'Synced'; CountsPulled = 1; DeliveriesPulled = 0; RowsRejected = 0; Message = '' },
            [PSCustomObject]@{ HostName = 'PSBAR-AFD1'; Status = 'Unreachable'; CountsPulled = 0; DeliveriesPulled = 0; RowsRejected = 0; Message = 'off' }
        )
        $hostError = try { throw 'PSBAR-AFD1 is not reachable.' } catch { $_ }

        & $captured.OnComplete $results $hostError $captured.Context

        $state.Busy | Should -BeFalse
        Should -Invoke -ModuleName PSBar -CommandName Show-PSBarUiMessage -Times 1 -Exactly -ParameterFilter { ($Text -like '*PSBAR-CAFE: Synced*') -and ($Text -like '*PSBAR-AFD1: Unreachable - off*') }
        Should -Invoke -ModuleName PSBar -CommandName Show-PSBarUiError -Times 0 -Exactly
        Should -Invoke -ModuleName PSBar -CommandName Import-PSBarStatusGrid -Times 1 -Exactly
    }

    It 'shows the error when there is no result at all' {
        InModuleScope PSBar -Parameters @{ State = $state } { Invoke-PSBarUiSync -State $State }
        $failure = try { throw 'The central database is locked.' } catch { $_ }

        & $captured.OnComplete @() $failure $captured.Context

        Should -Invoke -ModuleName PSBar -CommandName Show-PSBarUiError -Times 1 -Exactly -ParameterFilter { $Action -eq 'Synchroniseren' }
        $state.Busy | Should -BeFalse
    }

    It 'does not start a second action while one runs' {
        $state.Busy = $true

        InModuleScope PSBar -Parameters @{ State = $state } { Invoke-PSBarUiSync -State $State }

        Should -Invoke -ModuleName PSBar -CommandName Invoke-PSBarUiBackground -Times 0 -Exactly
    }
}

# Builds real WinForms controls, without showing them: only on Windows.
Describe 'The host list of Status' -Skip:([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
    BeforeAll {
        InModuleScope PSBar { Import-PSBarUiAssembly }
    }

    BeforeEach {
        $form = New-Object -TypeName System.Windows.Forms.Form
        $form.Tag = @{ HostRole = 'Central'; LastAction = $null }
        $page = InModuleScope PSBar -Parameters @{ Form = $form } { New-PSBarStatusTab -Form $Form }
        $state = $page.Tag
    }

    AfterEach {
        $state.Timer.Dispose()
        $form.Dispose()
    }

    It 'shows a card per host, the problems first, with the issues in red or orange' {
        $state.Results = @(
            (New-StatusResult -HostName 'PSBAR-CAFE' -Status 'Healthy'),
            (New-StatusResult -HostName 'PSBAR-AFD1' -Status 'Warning' -Issues 'Task: not registered.', 'Clock: 200 s.'),
            (New-StatusResult -HostName 'PSBAR-X' -Status 'Unreachable' -Issues 'WinRM cannot complete the operation.')
        )

        InModuleScope PSBar -Parameters @{ State = $state } { Show-PSBarStatusList -State $State }

        $cards = @($state.List.Controls)
        @($cards | ForEach-Object { $_.Tag.Card.HostName }) -join ',' | Should -Be 'PSBAR-X,PSBAR-AFD1,PSBAR-CAFE'
        $cards[1].Controls.Find('HostCardMessage', $true)[0].Text | Should -Be 'Task: not registered. | Clock: 200 s.'
        $cards[0].Controls.Find('HostCardMessage', $true)[0].ForeColor.ToArgb() | Should -Be (InModuleScope PSBar { Get-PSBarUiColor -Name DangerText }).ToArgb()
        $cards[1].Controls.Find('HostCardMessage', $true)[0].ForeColor.ToArgb() | Should -Be (InModuleScope PSBar { Get-PSBarUiColor -Name WarningText }).ToArgb()
        $cards[2].Controls.Find('HostCardMessage', $true)[0].Text | Should -Be 'Alles in orde.'
        $cards[2].Controls.Find('HostCardVersion', $true)[0].Text | Should -Be '1.4.0'
        $cards[2].Controls.Find('HostCardSync', $true)[0].Text | Should -Be ([datetime]::SpecifyKind([datetime]'2026-12-14T09:30:00', [DateTimeKind]::Utc)).ToLocalTime().ToString('dd-MM-yyyy HH:mm')
        $cards[2].BackColor.ToArgb() | Should -Be (InModuleScope PSBar { Get-PSBarUiColor -Name Surface }).ToArgb()

        # The figures count every host.
        $page.Controls.Find('SummaryHosts', $true)[0].Text | Should -Be '3'
        $page.Controls.Find('SummaryUnreachable', $true)[0].Text | Should -Be '1'
    }

    It 'hides the Healthy hosts with the filter Problemen, and says so when nothing is left' {
        $state.Results = @((New-StatusResult -HostName 'PSBAR-CAFE' -Status 'Healthy'))
        InModuleScope PSBar -Parameters @{ State = $state } { Select-PSBarUiSegment -Segment $State.Filter -Value 'Problemen' }

        @($state.List.Controls | Where-Object { $_.Name -like 'HostCard*' }).Count | Should -Be 0
        $state.List.Controls['StatusListEmpty'].Text | Should -Be 'Geen hosts met problemen.'
        $page.Controls.Find('SummaryHealthy', $true)[0].Text | Should -Be '1'

        InModuleScope PSBar -Parameters @{ State = $state } { Select-PSBarUiSegment -Segment $State.Filter -Value 'Alle' }
        @($state.List.Controls | Where-Object { $_.Name -like 'HostCard*' }).Count | Should -Be 1
    }

    It 'refreshes every 60 seconds, and the check box turns that off' {
        $state.Timer.Interval | Should -Be 60000
        $state.AutoRefresh.Checked | Should -BeTrue

        $state.Timer.Enabled = $true
        $state.AutoRefresh.Checked = $false

        $state.Timer.Enabled | Should -BeFalse
    }
}
