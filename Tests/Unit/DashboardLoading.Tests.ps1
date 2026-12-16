BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

    # A stand-in for a TabControl in a window, without WinForms.
    function New-FakeTabControl {
        param ([bool]$WindowVisible = $true, [hashtable]$PageTag)
        $window = [PSCustomObject]@{ Visible = $WindowVisible }
        $page = [PSCustomObject]@{ Name = 'Count'; Tag = $PageTag }
        $tabs = [PSCustomObject]@{ SelectedTab = $page; Window = $window }
        Add-Member -InputObject $tabs -MemberType ScriptMethod -Name FindForm -Value { $this.Window }
        $tabs
    }
}

Describe 'Invoke-PSBarUiTabFirstShow' {
    It 'loads the data of the visible tab once, the first time' {
        $calls = @{ Count = 0 }
        $tag = @{ OnFirstShow = { param ($tabTag) $tabTag.Seen = $true; $calls.Count++ } }
        $tabs = New-FakeTabControl -PageTag $tag

        InModuleScope PSBar -Parameters @{ Tabs = $tabs } {
            Invoke-PSBarUiTabFirstShow -TabControl $Tabs
            Invoke-PSBarUiTabFirstShow -TabControl $Tabs
        }

        $calls.Count | Should -Be 1
        $tag.FirstShown | Should -BeTrue
        $tag.Seen | Should -BeTrue
    }

    It 'loads nothing while the window is not visible yet' {
        $calls = @{ Count = 0 }
        $tag = @{ OnFirstShow = { $calls.Count++ } }
        $tabs = New-FakeTabControl -WindowVisible $false -PageTag $tag

        InModuleScope PSBar -Parameters @{ Tabs = $tabs } { Invoke-PSBarUiTabFirstShow -TabControl $Tabs }

        $calls.Count | Should -Be 0
        $tag.ContainsKey('FirstShown') | Should -BeFalse
    }

    It 'does nothing for a tab without OnFirstShow' {
        $tabs = New-FakeTabControl -PageTag @{ Something = 1 }
        { InModuleScope PSBar -Parameters @{ Tabs = $tabs } { Invoke-PSBarUiTabFirstShow -TabControl $Tabs } } | Should -Not -Throw
    }
}

Describe 'The pool of background runspaces' {
    AfterEach {
        InModuleScope PSBar { Close-PSBarUiRunspacePool }
    }

    It 'opens without waiting, is used by background work once it is open, and is closed again' {
        $fakeTimer = [PSCustomObject]@{ Interval = 0; Tag = $null; Handler = $null }
        Add-Member -InputObject $fakeTimer -MemberType ScriptMethod -Name Add_Tick -Value { param ($handler) $this.Handler = $handler }
        Add-Member -InputObject $fakeTimer -MemberType ScriptMethod -Name Start -Value { }
        Add-Member -InputObject $fakeTimer -MemberType ScriptMethod -Name Stop -Value { }
        Add-Member -InputObject $fakeTimer -MemberType ScriptMethod -Name Dispose -Value { }
        Mock -ModuleName PSBar -CommandName New-Object -ParameterFilter { $TypeName -eq 'System.Windows.Forms.Timer' } -MockWith { $fakeTimer }
        $captured = @{ Result = $null; Error = $null }
        $onComplete = { param ($Result, $ErrorRecord) $captured.Result = $Result; $captured.Error = $ErrorRecord }

        $opened = InModuleScope PSBar {
            Open-PSBarUiRunspacePool
            $pool = $script:PSBarUiRunspacePool
            $deadline = [DateTime]::UtcNow.AddMinutes(2)
            while (($pool.RunspacePoolStateInfo.State -ne 'Opened') -and ([DateTime]::UtcNow -lt $deadline)) { Start-Sleep -Milliseconds 100 }
            [string]$pool.RunspacePoolStateInfo.State
        }
        $opened | Should -Be 'Opened'

        InModuleScope PSBar -Parameters @{ OnComplete = $onComplete } {
            Invoke-PSBarUiBackground -ScriptBlock { (Get-Command -Name Get-PSBarStock).Source } -OnComplete $OnComplete
        }
        # The shared pool, no runspace of its own.
        $fakeTimer.Tag.Runspace | Should -BeNullOrEmpty
        $fakeTimer.Tag.PowerShell.RunspacePool | Should -Not -BeNullOrEmpty
        $fakeTimer.Tag.Handle.AsyncWaitHandle.WaitOne([TimeSpan]::FromMinutes(2)) | Should -BeTrue
        & $fakeTimer.Handler $fakeTimer
        $captured.Error | Should -BeNullOrEmpty
        @($captured.Result) | Should -Be @('PSBar')

        InModuleScope PSBar { Close-PSBarUiRunspacePool; $null -eq $script:PSBarUiRunspacePool } | Should -BeTrue
    }

    It 'leaves an open pool alone when it is opened again' {
        $same = InModuleScope PSBar {
            Open-PSBarUiRunspacePool
            $first = $script:PSBarUiRunspacePool
            Open-PSBarUiRunspacePool
            [object]::ReferenceEquals($first, $script:PSBarUiRunspacePool)
        }
        $same | Should -BeTrue
    }
}

# Builds real WinForms controls, without showing them: only on Windows.
Describe 'Skeleton loading' -Skip:([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
    BeforeAll {
        InModuleScope PSBar { Import-PSBarUiAssembly }
        function Get-ThemeArgb {
            param ([string]$Name)
            (InModuleScope PSBar -Parameters @{ Name = $Name } { Get-PSBarUiColor -Name $Name }).ToArgb()
        }
    }

    It 'draws a grey bar, and a lighter shine where the phase is' {
        $bitmap = New-Object -TypeName System.Drawing.Bitmap -ArgumentList 400, 20
        $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
        try {
            InModuleScope PSBar -Parameters @{ Graphics = $graphics } {
                $base  = Get-PSBarUiColor -Name SkeletonBase
                $shine = Get-PSBarUiColor -Name SkeletonShine
                Write-PSBarUiShimmer -Graphics $Graphics -Bounds ([System.Drawing.Rectangle]::new(0, 0, 400, 20)) -Phase 300 -Base $base -Shine $shine
            }
            $bitmap.GetPixel(20, 10).ToArgb() | Should -Be (Get-ThemeArgb -Name SkeletonBase)
            # In the middle of the shine the bar is lighter than the base.
            $bitmap.GetPixel(300, 10).R | Should -BeGreaterThan ([System.Drawing.Color]::FromArgb((Get-ThemeArgb -Name SkeletonBase)).R)
        }
        finally {
            $graphics.Dispose()
            $bitmap.Dispose()
        }
    }

    It 'draws the skeleton of a table in the shape of rows' {
        $skeleton = InModuleScope PSBar { New-PSBarUiSkeleton -Name 'TestSkeleton' -Kind Table }
        $bitmap = New-Object -TypeName System.Drawing.Bitmap -ArgumentList 600, 300
        try {
            $skeleton.Visible = $true
            $skeleton.Size = New-Object -TypeName System.Drawing.Size -ArgumentList 600, 300
            $skeleton.DrawToBitmap($bitmap, (New-Object -TypeName System.Drawing.Rectangle -ArgumentList 0, 0, 600, 300))
            # The first bar of the first row starts at 2 % of the width, at 56 pixels.
            $bitmap.GetPixel(20, 62).ToArgb() | Should -Be (Get-ThemeArgb -Name SkeletonBase)
            # Between two rows: the white of the table.
            $bitmap.GetPixel(20, 90).ToArgb() | Should -Be (Get-ThemeArgb -Name Surface)
        }
        finally {
            $bitmap.Dispose()
            $skeleton.Dispose()
        }
    }

    Context 'Set-PSBarUiLoading on the tab Tellen' {
        BeforeEach {
            $form = New-Object -TypeName System.Windows.Forms.Form
            $page = InModuleScope PSBar -Parameters @{ Form = $form } { New-PSBarCountTab -Form $Form }
            $grid = $page.Controls['CountGrid']
            $loading = $grid.Tag.Loading
        }

        AfterEach {
            InModuleScope PSBar -Parameters @{ Loading = $loading } { Set-PSBarUiLoading -Target $Loading -Loading $false }
            $form.Dispose()
        }

        It 'shows the skeleton and grey bars for the figures the first time, and the data afterwards' {
            InModuleScope PSBar -Parameters @{ Loading = $loading } { Set-PSBarUiLoading -Target $Loading -Loading $true }

            $grid.Visible | Should -BeFalse
            $loading.Skeleton.Visible | Should -BeTrue
            $loading.Buttons.Enabled | Should -BeFalse
            $page.Controls.Find('SummarySkeletonProducts', $true)[0].Visible | Should -BeTrue
            $page.Controls.Find('SummaryProducts', $true)[0].Visible | Should -BeFalse
            $loading.Skeleton.Tag.Timer | Should -Not -BeNullOrEmpty

            InModuleScope PSBar -Parameters @{ Loading = $loading } { Set-PSBarUiLoading -Target $Loading -Loading $false }

            $grid.Visible | Should -BeTrue
            $loading.Skeleton.Visible | Should -BeFalse
            $loading.Buttons.Enabled | Should -BeTrue
            $page.Controls.Find('SummarySkeletonProducts', $true)[0].Visible | Should -BeFalse
            $page.Controls.Find('SummaryProducts', $true)[0].Visible | Should -BeTrue
            $loading.Skeleton.Tag.Timer | Should -BeNullOrEmpty
        }

        It 'keeps the data in view with -KeepData, and only greys out the buttons' {
            InModuleScope PSBar -Parameters @{ Loading = $loading } { Set-PSBarUiLoading -Target $Loading -Loading $true -KeepData }

            $grid.Visible | Should -BeTrue
            $loading.Skeleton.Visible | Should -BeFalse
            $loading.Buttons.Enabled | Should -BeFalse
        }

        It 'reads the products in the background and then fills the grid, sorted, with the categories as filter' {
            $captured = @{ OnComplete = $null; Context = $null }
            Mock -ModuleName PSBar -CommandName Invoke-PSBarUiBackground -MockWith { $captured.OnComplete = $OnComplete; $captured.Context = $Context }

            InModuleScope PSBar -Parameters @{ Grid = $grid; Form = $form } { Import-PSBarCountGrid -Grid $Grid -Form $Form }
            $loading.Skeleton.Visible | Should -BeTrue

            $lines = @(
                [PSCustomObject]@{ Product = 'Water'; Category = 'Water'; LastCountQuantity = 5; ProductId = 'b'; LastCountUtc = $null }
                [PSCustomObject]@{ Product = 'Cola'; Category = 'Frisdrank'; LastCountQuantity = $null; ProductId = 'a'; LastCountUtc = $null }
            )
            & $captured.OnComplete $lines $null $captured.Context

            $loading.Skeleton.Visible | Should -BeFalse
            @($grid.Rows | ForEach-Object { $_.Cells['Product'].Value }) | Should -Be @('Cola', 'Water')
            $grid.Rows[0].Cells['Previous'].Value | Should -Be '-'
            $grid.Rows[0].Tag | Should -Be 'a'
            @($grid.Tag.CategoryFilter.Controls | ForEach-Object { $_.Text }) | Should -Be @('Alle', 'Frisdrank', 'Water')
            $page.Controls.Find('SummaryProducts', $true)[0].Text | Should -Be '2'
        }

        It 'shows the error and keeps the grid when reading fails' {
            $captured = @{ OnComplete = $null; Context = $null }
            Mock -ModuleName PSBar -CommandName Invoke-PSBarUiBackground -MockWith { $captured.OnComplete = $OnComplete; $captured.Context = $Context }
            Mock -ModuleName PSBar -CommandName Show-PSBarUiError -MockWith { }

            InModuleScope PSBar -Parameters @{ Grid = $grid; Form = $form } { Import-PSBarCountGrid -Grid $Grid -Form $Form }
            $failure = New-Object -TypeName System.Management.Automation.ErrorRecord -ArgumentList ([Exception]'The database is locked.'), 'Test', 'NotSpecified', $null
            & $captured.OnComplete @() $failure $captured.Context

            Should -Invoke -ModuleName PSBar -CommandName Show-PSBarUiError -Times 1 -Exactly
            $loading.Skeleton.Visible | Should -BeFalse
            $grid.Rows.Count | Should -Be 0
        }
    }
}
