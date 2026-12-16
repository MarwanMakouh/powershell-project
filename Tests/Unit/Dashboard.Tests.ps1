BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force
}

Describe 'Get-PSBarDashboardTab' {
    It 'shows <Expected> on a <HostRole> host for the roles <Roles>' -ForEach @(
        @{ HostRole = 'Endpoint'; Roles = @('Teller'); Expected = 'Count,Stock' }
        @{ HostRole = 'Endpoint'; Roles = @('Teller', 'Manager'); Expected = 'Count,Stock' }
        @{ HostRole = 'Endpoint'; Roles = @('Teller', 'Manager', 'Admin'); Expected = 'Count,Stock' }
        @{ HostRole = 'Central'; Roles = @('Teller'); Expected = '' }
        @{ HostRole = 'Central'; Roles = @('Teller', 'Manager'); Expected = 'Stock,Order' }
        @{ HostRole = 'Central'; Roles = @('Teller', 'Manager', 'Admin'); Expected = 'Stock,Order,Status' }
        @{ HostRole = 'Endpoint'; Roles = @(); Expected = '' }
        @{ HostRole = 'Central'; Roles = @(); Expected = '' }
    ) {
        $tabs = @(InModuleScope PSBar -Parameters @{ HostRole = $HostRole; Roles = $Roles } {
                Get-PSBarDashboardTab -HostRole $HostRole -Role $Roles
            })

        (@($tabs | ForEach-Object { $_.Name }) -join ',') | Should -Be $Expected
    }

    It 'gives every tab a Dutch title and its own builder function' {
        $tabs = @(InModuleScope PSBar { Get-PSBarDashboardTab -HostRole Central -Role Teller, Manager, Admin })
        $tabs += @(InModuleScope PSBar { Get-PSBarDashboardTab -HostRole Endpoint -Role Teller })

        foreach ($tab in $tabs) {
            $tab.Title | Should -BeIn @('Tellen', 'Voorraad', 'Bestellen', 'Status')
            InModuleScope PSBar -Parameters @{ Builder = $tab.Builder } { Get-Command -Name $Builder -ErrorAction SilentlyContinue } |
                Should -Not -BeNullOrEmpty -Because "$($tab.Builder) builds the tab $($tab.Title)"
        }
    }
}

Describe 'ConvertTo-PSBarUiMessage' {
    It 'keeps only the message of an ErrorRecord, without the stack trace' {
        $record = try { throw 'The database is locked.' } catch { $_ }

        $message = InModuleScope PSBar -Parameters @{ Record = $record } { ConvertTo-PSBarUiMessage -InputObject $Record }

        $message | Should -Be 'The database is locked.'
        $record.ScriptStackTrace | Should -Not -BeNullOrEmpty
        $message | Should -Not -Match '(?m)^at '
    }

    It 'skips the wrapper of a .NET method call' {
        $record = try { [IO.File]::ReadAllText('Z:\does\not\exist-4711.txt') } catch { $_ }

        $message = InModuleScope PSBar -Parameters @{ Record = $record } { ConvertTo-PSBarUiMessage -InputObject $Record }

        $message | Should -Not -BeLike 'Exception calling*'
        $message | Should -BeLike '*exist-4711*'
    }

    It 'leaves out stack trace and position lines of a text' {
        $text = "Could not connect to PSBAR-CAFE.`r`n   at System.Management.Automation.Runspaces.Foo()`r`nAt line:1 char:1`r`n+ Sync-PSBarData`r`n+ ~~~~~~~~~~~~~~"

        $message = InModuleScope PSBar -Parameters @{ Text = $text } { ConvertTo-PSBarUiMessage -InputObject $Text }

        $message | Should -Be 'Could not connect to PSBAR-CAFE.'
    }

    It 'removes the wrapper text in the middle of a message, keeps a repeated line once, and explains a read-only database' {
        # What New-PSBarStockCount gave in the lab for a member of PSBar-Tellers before version 1.4.0 gave the groups their rights.
        $text = "Database query failed: BEGIN IMMEDIATE;. Exception calling `"Fill`" with `"1`" argument(s): `"attempt to write a readonly database`r`nattempt to write a readonly database`""

        $message = InModuleScope PSBar -Parameters @{ Text = $text } { ConvertTo-PSBarUiMessage -InputObject $Text }
        $lines = @($message -split '\r?\n')

        $message | Should -Not -BeLike '*Exception calling*'
        $lines[0] | Should -Be 'Database query failed: BEGIN IMMEDIATE;. attempt to write a readonly database'
        @($lines | Where-Object { $_ -like '*attempt to write a readonly database*' }).Count | Should -Be 1
        $lines[-1] | Should -BeLike '*Install-PSBar*'
    }

    It 'shortens a very long message and never returns an empty one' {
        InModuleScope PSBar { (ConvertTo-PSBarUiMessage -InputObject ('x' * 900)).Length } | Should -Be 500
        InModuleScope PSBar { ConvertTo-PSBarUiMessage -InputObject '' } | Should -Be 'Unknown error.'
    }
}

Describe 'Show-PSBarUiError' {
    BeforeEach {
        Mock -ModuleName PSBar -CommandName Show-PSBarUiMessage -MockWith { }
        Mock -ModuleName PSBar -CommandName Write-PSBarLog -MockWith { }
    }

    It 'shows an understandable message without a stack trace, and logs the error' {
        $record = try { throw 'The location Cafetaria does not exist.' } catch { $_ }

        InModuleScope PSBar -Parameters @{ Record = $record } { Show-PSBarUiError -ErrorRecord $Record -Action 'De voorraad ophalen' }

        Should -Invoke -ModuleName PSBar -CommandName Show-PSBarUiMessage -Times 1 -Exactly -ParameterFilter {
            ($Icon -eq 'Error') -and ($Text -like 'De voorraad ophalen is niet gelukt:*The location Cafetaria does not exist.') -and ($Text -notmatch '(?m)^\s*at ')
        }
        Should -Invoke -ModuleName PSBar -CommandName Write-PSBarLog -Times 1 -Exactly -ParameterFilter {
            ($Level -eq 'Error') -and ($Message -like "*'De voorraad ophalen' failed: The location Cafetaria does not exist.")
        }
        # The stack trace only goes to the log, at level Debug.
        Should -Invoke -ModuleName PSBar -CommandName Write-PSBarLog -Times 1 -Exactly -ParameterFilter { ($Level -eq 'Debug') -and ($Message -like '*stack trace*') }
    }
}

Describe 'Invoke-PSBarUiBackground and Complete-PSBarUiBackground' {
    BeforeEach {
        # A stand-in for System.Windows.Forms.Timer: the test fires the tick itself.
        $fakeTimer = [PSCustomObject]@{ Interval = 0; Tag = $null; Handler = $null; Started = $false; Stopped = $false; Disposed = $false }
        Add-Member -InputObject $fakeTimer -MemberType ScriptMethod -Name Add_Tick -Value { param ($handler) $this.Handler = $handler }
        Add-Member -InputObject $fakeTimer -MemberType ScriptMethod -Name Start -Value { $this.Started = $true }
        Add-Member -InputObject $fakeTimer -MemberType ScriptMethod -Name Stop -Value { $this.Stopped = $true }
        Add-Member -InputObject $fakeTimer -MemberType ScriptMethod -Name Dispose -Value { $this.Disposed = $true }
        Mock -ModuleName PSBar -CommandName New-Object -ParameterFilter { $TypeName -eq 'System.Windows.Forms.Timer' } -MockWith { $fakeTimer }

        $control  = [PSCustomObject]@{ Enabled = $true }
        $form     = [PSCustomObject]@{ UseWaitCursor = $false }
        $captured = @{ Called = 0; Result = $null; Error = $null }
        # Made here, not in InModuleScope, so it can reach $captured when it is called.
        $onComplete = { param ($Result, $ErrorRecord) $captured.Called++; $captured.Result = $Result; $captured.Error = $ErrorRecord }
    }

    It 'runs the work in a runspace with the module loaded, then calls back on the tick' {
        InModuleScope PSBar -Parameters @{ OnComplete = $onComplete; Control = $control; Form = $form } {
            Invoke-PSBarUiBackground -ScriptBlock { param ($prefix) "$prefix $((Get-Command -Name Get-PSBarStock).Source)" } -ArgumentList 'loaded:' `
                -OnComplete $OnComplete -Control $Control -Form $Form -IntervalMilliseconds 50
        }

        # While it runs: the button disabled, the wait cursor on, the timer started.
        $control.Enabled | Should -BeFalse
        $form.UseWaitCursor | Should -BeTrue
        $fakeTimer.Started | Should -BeTrue
        $fakeTimer.Interval | Should -Be 50
        $captured.Called | Should -Be 0

        $fakeTimer.Tag.Handle.AsyncWaitHandle.WaitOne([TimeSpan]::FromMinutes(2)) | Should -BeTrue
        & $fakeTimer.Handler $fakeTimer

        $captured.Called | Should -Be 1
        $captured.Error | Should -BeNullOrEmpty
        @($captured.Result) | Should -Be @('loaded: PSBar')
        $control.Enabled | Should -BeTrue
        $form.UseWaitCursor | Should -BeFalse
        $fakeTimer.Stopped | Should -BeTrue
        $fakeTimer.Disposed | Should -BeTrue
    }

    It 'does nothing on a tick while the work still runs' {
        InModuleScope PSBar -Parameters @{ OnComplete = $onComplete } {
            Invoke-PSBarUiBackground -ScriptBlock { 1 } -OnComplete $OnComplete
        }
        # A tick that sees an unfinished handle.
        $running = $fakeTimer.Tag
        $fakeTimer.Tag = @{ Handle = [PSCustomObject]@{ IsCompleted = $false } }

        & $fakeTimer.Handler $fakeTimer

        $captured.Called | Should -Be 0
        $fakeTimer.Stopped | Should -BeFalse
        # Then let the real run finish and clean up.
        $null = $running.Handle.AsyncWaitHandle.WaitOne([TimeSpan]::FromMinutes(2))
        $fakeTimer.Tag = $running
        & $fakeTimer.Handler $fakeTimer
        $captured.Called | Should -Be 1
    }

    It 'gives the ErrorRecord of a terminating error to the callback' {
        InModuleScope PSBar -Parameters @{ OnComplete = $onComplete; Control = $control } {
            Invoke-PSBarUiBackground -ScriptBlock { throw 'The central database is not reachable.' } -OnComplete $OnComplete -Control $Control
        }
        $null = $fakeTimer.Tag.Handle.AsyncWaitHandle.WaitOne([TimeSpan]::FromMinutes(2))
        & $fakeTimer.Handler $fakeTimer

        $captured.Error | Should -BeOfType [System.Management.Automation.ErrorRecord]
        $captured.Error.Exception.Message | Should -Be 'The central database is not reachable.'
        $control.Enabled | Should -BeTrue
    }

    It 'gives the first error of the error stream to the callback, with the output' {
        $ps = [System.Management.Automation.PowerShell]::Create()
        $null = $ps.AddScript("'partial'; Write-Error 'PSBAR-AFD1 did not answer.'")
        $handle = $ps.BeginInvoke()
        $null = $handle.AsyncWaitHandle.WaitOne([TimeSpan]::FromMinutes(1))
        $state = @{ PowerShell = $ps; Runspace = $null; Handle = $handle; Timer = $null; OnComplete = $onComplete
                    Control = $control; Form = $form; ControlWasEnabled = $true; StartFailure = $null }

        InModuleScope PSBar -Parameters @{ State = $state } { Complete-PSBarUiBackground -State $State }

        @($captured.Result) | Should -Be @('partial')
        $captured.Error.Exception.Message | Should -Be 'PSBAR-AFD1 did not answer.'
    }

    It 'shows an error of the callback itself instead of losing it' {
        Mock -ModuleName PSBar -CommandName Show-PSBarUiError -MockWith { }
        $state = @{ PowerShell = $null; Runspace = $null; Handle = $null; Timer = $null; OnComplete = { throw 'callback broke' }
                    Control = $control; Form = $form; ControlWasEnabled = $false; StartFailure = $null }

        InModuleScope PSBar -Parameters @{ State = $state } { Complete-PSBarUiBackground -State $State }

        Should -Invoke -ModuleName PSBar -CommandName Show-PSBarUiError -Times 1 -Exactly -ParameterFilter { $Action -eq 'Het resultaat verwerken' }
        # The control gets back the state it had before.
        $control.Enabled | Should -BeFalse
    }
}

Describe 'Show-PSBarDashboard' {
    BeforeEach {
        Mock -ModuleName PSBar -CommandName Test-PSBarStaThread -MockWith { $true }
        Mock -ModuleName PSBar -CommandName Import-PSBarUiAssembly -MockWith { }
        Mock -ModuleName PSBar -CommandName Start-Process -MockWith { }
        Mock -ModuleName PSBar -CommandName Write-PSBarLog -MockWith { }
        Mock -ModuleName PSBar -CommandName Show-PSBarUiMessage -MockWith { }
        Mock -ModuleName PSBar -CommandName Show-PSBarUiForm -MockWith { }
        Mock -ModuleName PSBar -CommandName New-PSBarDashboardForm -MockWith { [PSCustomObject]@{ Name = 'PSBarDashboard' } }
        Mock -ModuleName PSBar -CommandName Open-PSBarUiRunspacePool -MockWith { }
        Mock -ModuleName PSBar -CommandName Close-PSBarUiRunspacePool -MockWith { }
        Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith { @{ HostRole = 'Endpoint' } }
        Mock -ModuleName PSBar -CommandName Test-PSBarPermission -MockWith { $Role -eq 'Teller' }
    }

    It 'starts itself again with -STA when the thread is not STA, and stops this call' {
        Mock -ModuleName PSBar -CommandName Test-PSBarStaThread -MockWith { $false }

        Show-PSBarDashboard

        Should -Invoke -ModuleName PSBar -CommandName Start-Process -Times 1 -Exactly -ParameterFilter {
            $encoded = $ArgumentList[[array]::IndexOf($ArgumentList, '-EncodedCommand') + 1]
            $command = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($encoded))
            ($FilePath -match '(powershell|pwsh)\.exe$') -and ($ArgumentList -contains '-STA') -and
            ($command -like "Import-Module -Name '*PSBar.psd1'; Show-PSBarDashboard") -and
            # The console hides itself; the start is not hidden, or the dashboard would be too.
            ($ArgumentList -contains '-WindowStyle') -and ($ArgumentList -contains 'Hidden') -and ($WindowStyle -ne 'Hidden')
        }
        Should -Invoke -ModuleName PSBar -CommandName Get-PSBarConfig -Times 0 -Exactly
        Should -Invoke -ModuleName PSBar -CommandName Show-PSBarUiForm -Times 0 -Exactly
    }

    It 'opens the window with Tellen and Voorraad for a Teller on a bar location' {
        Show-PSBarDashboard

        Should -Invoke -ModuleName PSBar -CommandName Start-Process -Times 0 -Exactly
        Should -Invoke -ModuleName PSBar -CommandName New-PSBarDashboardForm -Times 1 -Exactly -ParameterFilter {
            ((@($Tab | ForEach-Object { $_.Name }) -join ',') -eq 'Count,Stock') -and ($HostRole -eq 'Endpoint') -and ((@($Role) -join ',') -eq 'Teller')
        }
        Should -Invoke -ModuleName PSBar -CommandName Show-PSBarUiForm -Times 1 -Exactly
        # The background runspaces load while the window is built, and close with it.
        Should -Invoke -ModuleName PSBar -CommandName Open-PSBarUiRunspacePool -Times 1 -Exactly
        Should -Invoke -ModuleName PSBar -CommandName Close-PSBarUiRunspacePool -Times 1 -Exactly
    }

    It 'shows a message and opens no window without any tab' {
        Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith { @{ HostRole = 'Central' } }

        Show-PSBarDashboard

        Should -Invoke -ModuleName PSBar -CommandName Show-PSBarUiMessage -Times 1 -Exactly -ParameterFilter { ($Icon -eq 'Warning') -and ($Text -like '*geen rol*') }
        Should -Invoke -ModuleName PSBar -CommandName New-PSBarDashboardForm -Times 0 -Exactly
        Should -Invoke -ModuleName PSBar -CommandName Show-PSBarUiForm -Times 0 -Exactly
        Should -Invoke -ModuleName PSBar -CommandName Write-PSBarLog -Times 1 -Exactly -ParameterFilter { $Level -eq 'Warning' }
    }

    It 'shows an error without a stack trace when the configuration cannot be read' {
        Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith { throw 'No PSBar configuration found.' }

        Show-PSBarDashboard

        Should -Invoke -ModuleName PSBar -CommandName Show-PSBarUiMessage -Times 1 -Exactly -ParameterFilter {
            ($Icon -eq 'Error') -and ($Text -like 'Het dashboard openen is niet gelukt:*No PSBar configuration found.') -and ($Text -notmatch '(?m)^\s*at ')
        }
        Should -Invoke -ModuleName PSBar -CommandName Write-PSBarLog -Times 1 -Exactly -ParameterFilter { $Level -eq 'Error' }
        Should -Invoke -ModuleName PSBar -CommandName Show-PSBarUiForm -Times 0 -Exactly
    }
}

# Builds real WinForms controls, without showing them: only on Windows.
Describe 'New-PSBarDashboardForm' -Skip:([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
    BeforeAll {
        InModuleScope PSBar { Import-PSBarUiAssembly }
    }

    It 'builds the tabs of an Admin on the central host and the status bar, without showing it' {
        $form = InModuleScope PSBar {
            $tabs = @(Get-PSBarDashboardTab -HostRole Central -Role Teller, Manager, Admin)
            New-PSBarDashboardForm -Tab $tabs -HostRole Central -Role Teller, Manager, Admin -UserName 'BAR\test.admin'
        }
        try {
            $tabControl = $form.Controls['Tabs']
            @($tabControl.TabPages | ForEach-Object { $_.Name }) -join ',' | Should -Be 'Stock,Order,Status'
            @($tabControl.TabPages | ForEach-Object { $_.Text }) -join ',' | Should -Be 'Voorraad,Bestellen,Status'
            $form.Visible | Should -BeFalse

            # Version 1.5.0: a side bar with a button per tab instead of the
            # classic tabs, the first one marked, and a top bar with its title.
            $sidebar = $form.Controls['Sidebar']
            $sidebar.Controls.Find('SidebarSubtitle', $true)[0].Text | Should -Be 'Beheer'
            $sidebar.Controls.Find('SidebarAvatar', $true)[0].Tag.Initials | Should -Be 'TA'
            $tabControl.Appearance | Should -Be ([System.Windows.Forms.TabAppearance]::FlatButtons)
            $tabControl.ItemSize.Height | Should -Be 1
            $navigation = $sidebar.Controls.Find('Navigation', $true)[0]
            @($navigation.Controls | ForEach-Object { $_.Text }) -join ',' | Should -Be 'Voorraad,Bestellen,Status'
            $active = (InModuleScope PSBar { Get-PSBarUiColor -Name NavActive }).ToArgb()
            $navigation.Controls['NavStock'].BackColor.ToArgb() | Should -Be $active
            $navigation.Controls['NavOrder'].BackColor.ToArgb() | Should -Not -Be $active
            $form.Controls['TopBar'].Controls.Find('TopBarTitle', $true)[0].Text | Should -Be 'Voorraad'
            $form.Controls['TopBar'].Controls.Find('TopBarSubtitle', $true)[0].Text | Should -BeLike 'Alle locaties *'
            # Every tab has its bar with key figures.
            foreach ($page in $tabControl.TabPages) { $page.Controls['SummaryArea'] | Should -Not -BeNullOrEmpty -Because $page.Name }

            $status = $form.Controls['StatusBar']
            $status.Items['StatusHostName'].Text | Should -Be "Host: $env:COMPUTERNAME (Central)"
            $status.Items['StatusUser'].Text | Should -Be 'Gebruiker: BAR\test.admin'
            $status.Items['StatusRole'].Text | Should -Be 'Rol: Admin'
            $status.Items['StatusLastAction'].Text | Should -BeLike 'Laatste actie: *Dashboard geopend'

            InModuleScope PSBar -Parameters @{ Form = $form } { Set-PSBarUiLastAction -Form $Form -Text 'Voorraad vernieuwd' }
            $status.Items['StatusLastAction'].Text | Should -BeLike 'Laatste actie: *Voorraad vernieuwd'
        }
        finally {
            $form.Dispose()
        }
    }
}
