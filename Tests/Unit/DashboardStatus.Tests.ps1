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
Describe 'The table of Status' -Skip:([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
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

    It 'colours every row by its status and joins the issues' {
        $state.Results = @(
            (New-StatusResult -HostName 'PSBAR-CAFE' -Status 'Healthy'),
            (New-StatusResult -HostName 'PSBAR-AFD1' -Status 'Warning' -Issues 'Task: not registered.', 'Clock: 200 s.'),
            (New-StatusResult -HostName 'PSBAR-X' -Status 'Unreachable')
        )

        InModuleScope PSBar -Parameters @{ State = $state } { Show-PSBarStatusGrid -State $State }

        $grid = $state.Grid
        $grid.Rows.Count | Should -Be 3
        $grid.Rows[0].DefaultCellStyle.BackColor.ToArgb() | Should -Be (InModuleScope PSBar { Get-PSBarUiColor -Name Success }).ToArgb()
        $grid.Rows[1].DefaultCellStyle.BackColor.ToArgb() | Should -Be (InModuleScope PSBar { Get-PSBarUiColor -Name Warning }).ToArgb()
        $grid.Rows[2].DefaultCellStyle.BackColor.ToArgb() | Should -Be (InModuleScope PSBar { Get-PSBarUiColor -Name Danger }).ToArgb()
        $grid.Rows[1].Cells['Issues'].Value | Should -Be 'Task: not registered. | Clock: 200 s.'
        $grid.Rows[0].Cells['Version'].Value | Should -Be '1.4.0'
        $grid.Rows[0].Cells['LastSync'].Value | Should -Be ([datetime]::SpecifyKind([datetime]'2026-12-14T09:30:00', [DateTimeKind]::Utc)).ToLocalTime().ToString('dd-MM-yyyy HH:mm')
    }

    It 'shows the column Drift only when the results have DriftCount' {
        $state.Results = @(New-StatusResult -WithoutDrift)
        InModuleScope PSBar -Parameters @{ State = $state } { Show-PSBarStatusGrid -State $State }
        $state.Grid.Columns['DriftCount'].Visible | Should -BeFalse

        $state.Results = @(New-StatusResult)
        InModuleScope PSBar -Parameters @{ State = $state } { Show-PSBarStatusGrid -State $State }
        $state.Grid.Columns['DriftCount'].Visible | Should -BeTrue
        $state.Grid.Rows[0].Cells['DriftCount'].Value | Should -Be '0'
    }

    It 'refreshes every 60 seconds, and the check box turns that off' {
        $state.Timer.Interval | Should -Be 60000
        $state.AutoRefresh.Checked | Should -BeTrue

        $state.Timer.Enabled = $true
        $state.AutoRefresh.Checked = $false

        $state.Timer.Enabled | Should -BeFalse
    }
}
