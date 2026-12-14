BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force
    $savedProgramData = $env:ProgramData
    $arguments = '-NoProfile -WindowStyle Hidden -Command "Show-PSBarDashboard"'
    $program = Join-Path -Path $env:SystemRoot -ChildPath 'System32\WindowsPowerShell\v1.0\powershell.exe'
}

AfterAll {
    $env:ProgramData = $savedProgramData
}

Describe 'Get-PSBarShortcutDefinition' {
    It 'gives PSBar Tellen on a bar location and PSBar Beheer on the central host' {
        (InModuleScope PSBar { Get-PSBarShortcutDefinition -HostRole Endpoint }).Name | Should -Be 'PSBar Tellen'
        (InModuleScope PSBar { Get-PSBarShortcutDefinition -HostRole Central }).Name | Should -Be 'PSBar Beheer'
    }

    It 'starts the dashboard with powershell.exe, without a visible console' {
        $definition = InModuleScope PSBar { Get-PSBarShortcutDefinition -HostRole Endpoint }

        $definition.Program | Should -Be 'powershell.exe'
        $definition.Arguments | Should -Be $arguments
    }
}

Describe 'Set-PSBarStartMenuShortcut' {
    BeforeEach {
        $env:ProgramData = Join-Path -Path $TestDrive -ChildPath ('ProgramData-' + [guid]::NewGuid().ToString('N'))
        $expectedPath = Join-Path -Path $env:ProgramData -ChildPath 'Microsoft\Windows\Start Menu\Programs\PSBar Tellen.lnk'

        # A stand-in for the COM object WScript.Shell and the shortcut it opens.
        $link = [PSCustomObject]@{ TargetPath = ''; Arguments = ''; Description = ''; WorkingDirectory = ''; IconLocation = ''; WindowStyle = 1; Saved = 0 }
        Add-Member -InputObject $link -MemberType ScriptMethod -Name Save -Value { $this.Saved++ }
        $shell = [PSCustomObject]@{ Link = $link; Opened = $null }
        Add-Member -InputObject $shell -MemberType ScriptMethod -Name CreateShortcut -Value { param ($path) $this.Opened = $path; $this.Link }
        Mock -ModuleName PSBar -CommandName New-Object -ParameterFilter { $ComObject -eq 'WScript.Shell' } -MockWith { $shell }
        Mock -ModuleName PSBar -CommandName Write-PSBarLog -MockWith { }
    }

    It 'makes the shortcut in the start menu of all users, in a normal window, to Windows PowerShell' {
        $result = InModuleScope PSBar -Parameters @{ Arguments = $arguments } { Set-PSBarStartMenuShortcut -Name 'PSBar Tellen' -Arguments $Arguments -Description 'test' }

        $result.Change | Should -Be 'Created'
        $result.Path | Should -Be $expectedPath
        $shell.Opened | Should -Be $expectedPath
        $link.TargetPath | Should -Be $program
        $link.Arguments | Should -Be $arguments
        $link.WindowStyle | Should -Be 1
        $link.Saved | Should -Be 1
        Test-Path -Path (Split-Path -Path $expectedPath -Parent) | Should -BeTrue
    }

    It 'leaves a correct shortcut alone' {
        $null = New-Item -Path $expectedPath -ItemType File -Force
        $link.TargetPath  = $program
        $link.Arguments   = $arguments
        $link.WindowStyle = 1

        $result = InModuleScope PSBar -Parameters @{ Arguments = $arguments } { Set-PSBarStartMenuShortcut -Name 'PSBar Tellen' -Arguments $Arguments }

        $result.Change | Should -Be 'Unchanged'
        $link.Saved | Should -Be 0
    }

    It 'corrects a shortcut with other arguments' {
        $null = New-Item -Path $expectedPath -ItemType File -Force
        $link.TargetPath = $program
        $link.Arguments  = '-NoProfile -Command "Show-PSBarDashboard"'

        $result = InModuleScope PSBar -Parameters @{ Arguments = $arguments } { Set-PSBarStartMenuShortcut -Name 'PSBar Tellen' -Arguments $Arguments }

        $result.Change | Should -Be 'Updated'
        $link.Arguments | Should -Be $arguments
        $link.Saved | Should -Be 1
    }

    It 'corrects a shortcut of version 1.4.0 before this fix, which started minimized' {
        $null = New-Item -Path $expectedPath -ItemType File -Force
        $link.TargetPath  = $program
        $link.Arguments   = $arguments
        $link.WindowStyle = 7

        $result = InModuleScope PSBar -Parameters @{ Arguments = $arguments } { Set-PSBarStartMenuShortcut -Name 'PSBar Tellen' -Arguments $Arguments }

        $result.Change | Should -Be 'Updated'
        $link.WindowStyle | Should -Be 1
    }

    It 'writes nothing under -WhatIf' {
        $null = InModuleScope PSBar -Parameters @{ Arguments = $arguments } { Set-PSBarStartMenuShortcut -Name 'PSBar Tellen' -Arguments $Arguments -WhatIf }

        $link.Saved | Should -Be 0
    }
}
