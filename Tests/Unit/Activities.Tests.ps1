BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

}

Describe 'ConvertTo-PSBarUtcText' {
    It 'keeps a UTC time as it is' {
        InModuleScope PSBar {
            $utc = [DateTime]::SpecifyKind([datetime]'2026-12-20 13:00:05', [DateTimeKind]::Utc)
            ConvertTo-PSBarUtcText -DateTime $utc | Should -BeExactly '2026-12-20T13:00:05Z'
        }
    }

    It 'converts a local time to UTC' {
        InModuleScope PSBar {
            $local = [DateTime]::SpecifyKind([datetime]'2026-12-20 14:00', [DateTimeKind]::Local)
            $expected = $local.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture)
            ConvertTo-PSBarUtcText -DateTime $local | Should -BeExactly $expected
        }
    }

    It 'reads a time without a time zone as local time by default, and as UTC with -UnspecifiedKind Utc' {
        InModuleScope PSBar {
            $unspecified = [datetime]'2026-07-01 14:00'
            $unspecified.Kind | Should -Be 'Unspecified'
            $asLocal = [DateTime]::SpecifyKind($unspecified, [DateTimeKind]::Local).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture)

            ConvertTo-PSBarUtcText -DateTime $unspecified | Should -BeExactly $asLocal
            ConvertTo-PSBarUtcText -DateTime $unspecified -UnspecifiedKind Utc | Should -BeExactly '2026-07-01T14:00:00Z'
        }
    }

    It 'drops fractions of a second, so the text always has the same layout' {
        InModuleScope PSBar {
            $utc = [DateTime]::SpecifyKind([datetime]'2026-12-20 13:00:05.987', [DateTimeKind]::Utc)
            ConvertTo-PSBarUtcText -DateTime $utc | Should -BeExactly '2026-12-20T13:00:05Z'
        }
    }
}

Describe 'ConvertTo-PSBarActivity' {
    It 'marks an activity without a location as one for all locations' {
        InModuleScope PSBar {
            $row = [PSCustomObject]@{
                Id = 'a1'; Name = 'Receptie'; ActivityTypeId = 't1'; TypeName = 'Feest'
                LocationId = $null; LocationName = $null; StartUtc = '2027-01-05T14:00:00Z'; EndUtc = '2027-01-05T17:00:00Z'; Notes = $null
            }
            $activity = $row | ConvertTo-PSBarActivity

            $activity.PSObject.TypeNames | Should -Contain 'PSBar.Activity'
            $activity.AllLocations | Should -BeTrue
            $activity.Location | Should -BeNullOrEmpty
            $activity.Type | Should -Be 'Feest'
        }
    }

    It 'keeps the location of an activity for one location, also when the database gives DBNull for the notes' {
        InModuleScope PSBar {
            $row = [PSCustomObject]@{
                Id = 'a2'; Name = 'Kerstfeest'; ActivityTypeId = 't1'; TypeName = 'Feest'
                LocationId = 'l1'; LocationName = 'Cafetaria'; StartUtc = '2026-12-20T13:00:00Z'; EndUtc = '2026-12-20T17:00:00Z'; Notes = [DBNull]::Value
            }
            $activity = $row | ConvertTo-PSBarActivity

            $activity.AllLocations | Should -BeFalse
            $activity.Location | Should -Be 'Cafetaria'
            $activity.LocationId | Should -Be 'l1'
            $activity.Notes | Should -BeNullOrEmpty
        }
    }
}

Describe 'Activity cmdlets: conditions' {
    BeforeEach {
        Mock -ModuleName PSBar -CommandName Write-PSBarLog -MockWith { }
        Mock -ModuleName PSBar -CommandName Write-PSBarEventLogEntry -MockWith { }
        $hostRole = 'Endpoint'
        Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith {
            @{ HostRole = $hostRole; Roles = @{ Teller = @('BAR\PSBar-Tellers'); Manager = @('BAR\PSBar-Managers'); Admin = @('BAR\PSBar-Admins') } }
        }
        Mock -ModuleName PSBar -CommandName Get-PSBarIdentityGroup -MockWith { 'BAR\PSBar-Managers' }
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -MockWith { }
    }

    It 'refuses <_> on an endpoint: the calendar is managed centrally' -ForEach @('New-PSBarActivityType', 'Get-PSBarActivityType', 'New-PSBarActivity', 'Get-PSBarActivity', 'Remove-PSBarActivity') {
        $arguments = @{
            'New-PSBarActivityType' = @{ Name = 'Feest' }
            'Get-PSBarActivityType' = @{}
            'New-PSBarActivity'     = @{ Name = 'Feest'; Type = 'Feest'; Start = [datetime]'2027-01-01 10:00'; End = [datetime]'2027-01-01 12:00' }
            'Get-PSBarActivity'     = @{}
            'Remove-PSBarActivity'  = @{ Id = [guid]::NewGuid(); Confirm = $false }
        }[$_]
        $command = $_

        { & $command @arguments } | Should -Throw -ExpectedMessage '*managed centrally*central host*'
        Should -Invoke -ModuleName PSBar -CommandName Invoke-PSBarQuery -Times 0 -Exactly
    }

    It 'refuses <_> without the Manager role' -ForEach @('New-PSBarActivityType', 'Get-PSBarActivityType', 'Get-PSBarActivity') {
        $hostRole = 'Central'
        Mock -ModuleName PSBar -CommandName Get-PSBarIdentityGroup -MockWith { 'BAR\PSBar-Tellers' }
        $arguments = @{ 'New-PSBarActivityType' = @{ Name = 'Feest' }; 'Get-PSBarActivityType' = @{}; 'Get-PSBarActivity' = @{} }[$_]
        $command = $_

        { & $command @arguments } | Should -Throw -ExpectedMessage '*Manager*'
        Should -Invoke -ModuleName PSBar -CommandName Invoke-PSBarQuery -Times 0 -Exactly
    }
}

Describe 'Activity cmdlets: parameters' {
    It '<_> is exported' -ForEach @('New-PSBarActivityType', 'Get-PSBarActivityType', 'New-PSBarActivity', 'Get-PSBarActivity', 'Remove-PSBarActivity') {
        (Get-Command -Name $_ -Module PSBar -ErrorAction SilentlyContinue) | Should -Not -BeNullOrEmpty
    }

    It 'New-PSBarActivity takes every column of a CSV file from the pipeline' {
        $parameters = (Get-Command -Name New-PSBarActivity).Parameters
        foreach ($name in 'Name', 'Type', 'Start', 'End', 'Location', 'Notes') {
            @($parameters[$name].Attributes | Where-Object { ($_ -is [System.Management.Automation.ParameterAttribute]) -and $_.ValueFromPipelineByPropertyName }).Count |
                Should -BeGreaterThan 0 -Because "the column $name of a CSV file must bind to -$name"
        }
    }

    It 'Remove-PSBarActivity asks for confirmation (ConfirmImpact High)' {
        $binding = (Get-Command -Name Remove-PSBarActivity).ScriptBlock.Attributes |
            Where-Object { $_ -is [System.Management.Automation.CmdletBindingAttribute] }
        $binding.SupportsShouldProcess | Should -BeTrue
        [string]$binding.ConfirmImpact | Should -Be 'High'
    }

    It 'New-PSBarActivityType refuses a default factor of 0 or less' {
        { New-PSBarActivityType -Name 'Niets' -DefaultFactor 0 -WhatIf } | Should -Throw
        { New-PSBarActivityType -Name 'Niets' -DefaultFactor -1 -WhatIf } | Should -Throw
    }

    It 'New-PSBarActivityType uses 1.5 as default factor' {
        $default = (Get-Command -Name New-PSBarActivityType).ScriptBlock.Ast.Body.ParamBlock.Parameters |
            Where-Object { $_.Name.VariablePath.UserPath -eq 'DefaultFactor' }
        $default.DefaultValue.Value | Should -Be 1.5
    }
}
