BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

    # Puts a configuration with the given Mail settings in the module's cache.
    function Set-TestMailConfig {
        param ([hashtable]$Mail)
        InModuleScope PSBar -Parameters @{ Mail = $Mail } {
            $script:PSBarConfig = @{
                HostRole  = 'Central'
                DataPath  = $TestDrive
                LogPath   = $TestDrive
                LogLevel  = 'Error'
                Endpoints = @()
                Roles     = @{ Teller = @('BAR\PSBar-Tellers'); Manager = @('BAR\PSBar-Managers'); Admin = @('BAR\PSBar-Admins') }
                Mail      = $Mail
            }
        }
    }

    # An order line as Get-PSBarOrderProposal returns it.
    function New-OrderLine {
        param ([string]$Supplier, [string]$Email, [string]$Location = 'Cafetaria', [string]$Product, [int]$Packs = 1)
        [PSCustomObject]@{
            PSTypeName    = 'PSBar.OrderLine'
            Location      = $Location
            Supplier      = $Supplier
            Product       = $Product
            CurrentStock  = 10
            AvgPerDay     = 4
            TargetStock   = 60
            PackSize      = 24
            Packs         = $Packs
            OrderQuantity = $Packs * 24
            Reason        = 'Consumption'
            SupplierEmail = $Email
        }
    }

    function Get-TestLines {
        New-OrderLine -Supplier 'Brouwerij Test' -Email 'bestel@brouwerij.test' -Product 'Leffe Blond 33cl' -Packs 2
        New-OrderLine -Supplier 'Drankcentrale' -Email 'order@drankcentrale.test' -Product 'Spa Blauw 50cl'
        New-OrderLine -Supplier 'Drankcentrale' -Email 'order@drankcentrale.test' -Location 'Afdelingsbar' -Product 'Kriek & Co'
    }
}

AfterAll {
    InModuleScope PSBar { $script:PSBarConfig = $null }
}

Describe 'Send-PSBarMail' {
    BeforeEach {
        Mock -ModuleName PSBar -CommandName Write-PSBarLog -MockWith { }
        # A folder that does not exist yet: Send-PSBarMail makes it.
        $pickup = Join-Path -Path $TestDrive -ChildPath ('mail-' + [guid]::NewGuid().ToString())
        Set-TestMailConfig -Mail @{ DeliveryMethod = 'PickupDirectory'; PickupDirectory = $pickup; From = 'psbar@bar.lab'; To = 'manager@bar.lab' }
        $attachment = Join-Path -Path $TestDrive -ChildPath 'bestelvoorstel_test.csv'
        Set-Content -Path $attachment -Value '"Supplier";"Product"'
    }

    It 'writes the mail as an .eml file with the subject and the attachment, without sending it' {
        $result = InModuleScope PSBar -Parameters @{ Attachment = $attachment } {
            Send-PSBarMail -To 'manager@bar.lab' -Subject 'PSBar order proposal test' -HtmlBody '<p>Test</p>' -Attachment $Attachment
        }

        $files = @(Get-ChildItem -Path $pickup -Filter '*.eml')
        $files.Count | Should -Be 1
        $text = Get-Content -Path $files[0].FullName -Raw
        $text | Should -Match '(?m)^Subject: PSBar order proposal test'
        $text | Should -Match '(?m)^To: manager@bar\.lab'
        $text | Should -Match '(?m)^From: psbar@bar\.lab'
        $text | Should -Match 'bestelvoorstel_test\.csv'
        $text | Should -Match 'text/html'

        $result.PSObject.TypeNames | Should -Contain 'PSBar.MailResult'
        $result.DeliveryMethod | Should -Be 'PickupDirectory'
        $result.Path | Should -Be $files[0].FullName
        $result.Attachments | Should -Be 'bestelvoorstel_test.csv'
        Should -Invoke -ModuleName PSBar -CommandName Write-PSBarLog -Times 1 -Exactly -ParameterFilter { $Level -eq 'Info' }
    }

    It 'releases the attachment after writing the mail' {
        $null = InModuleScope PSBar -Parameters @{ Attachment = $attachment } {
            Send-PSBarMail -To 'manager@bar.lab' -Subject 'Release test' -HtmlBody '<p>Test</p>' -Attachment $Attachment
        }

        # A file that is still open could not be removed.
        { Remove-Item -Path $attachment -ErrorAction Stop } | Should -Not -Throw
    }

    It 'refuses an attachment that does not exist' {
        {
            InModuleScope PSBar -Parameters @{ Missing = (Join-Path -Path $TestDrive -ChildPath 'missing.xlsx') } {
                Send-PSBarMail -To 'manager@bar.lab' -Subject 'Test' -HtmlBody '<p>Test</p>' -Attachment $Missing
            }
        } | Should -Throw -ExpectedMessage '*does not exist*'
    }

    It 'logs an Error and throws when the SMTP server cannot be reached' {
        Set-TestMailConfig -Mail @{ DeliveryMethod = 'Smtp'; SmtpServer = '127.0.0.1'; Port = 1; From = 'psbar@bar.lab' }

        {
            InModuleScope PSBar { Send-PSBarMail -To 'manager@bar.lab' -Subject 'Unreachable test' -HtmlBody '<p>Test</p>' }
        } | Should -Throw -ExpectedMessage "*'Unreachable test'*could not be sent (Smtp)*"
        Should -Invoke -ModuleName PSBar -CommandName Write-PSBarLog -Times 1 -Exactly -ParameterFilter { $Level -eq 'Error' }
    }
}

Describe 'Send-PSBarOrderProposal' {
    BeforeEach {
        Mock -ModuleName PSBar -CommandName Assert-PSBarHostRole -MockWith { }
        Mock -ModuleName PSBar -CommandName Assert-PSBarPermission -MockWith { }
        Mock -ModuleName PSBar -CommandName Write-PSBarLog -MockWith { }
        Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith {
            @{ HostRole = 'Central'; Mail = @{ DeliveryMethod = 'PickupDirectory'; PickupDirectory = 'C:\unused'; From = 'psbar@bar.lab'; To = 'bestellingen@bar.lab' } }
        }
        # The export writes a real file: the mock of Send-PSBarMail keeps the
        # check of the real function that every attachment exists.
        $exportFolders = New-Object -TypeName 'System.Collections.Generic.List[string]'
        Mock -ModuleName PSBar -CommandName Export-PSBarOrderProposal -MockWith {
            $null = New-Item -Path $Path -ItemType Directory -Force
            $file = Join-Path -Path $Path -ChildPath 'bestelvoorstel.xlsx'
            Set-Content -Path $file -Value 'test'
            $exportFolders.Add($Path)
            Get-Item -Path $file
        }
        Mock -ModuleName PSBar -CommandName Send-PSBarMail -MockWith {
            [PSCustomObject]@{ PSTypeName = 'PSBar.MailResult'; To = ($To -join ', '); Subject = $Subject }
        }
    }

    It 'sends one mail to Mail.To by default, with a table per supplier and the workbook' {
        $results = @(Get-TestLines | Send-PSBarOrderProposal)

        $results.Count | Should -Be 1
        Should -Invoke -ModuleName PSBar -CommandName Send-PSBarMail -Times 1 -Exactly
        Should -Invoke -ModuleName PSBar -CommandName Send-PSBarMail -Times 1 -Exactly -ParameterFilter {
            ($To -eq 'bestellingen@bar.lab') -and ($Subject -like 'PSBar order proposal 2*') -and
            ($HtmlBody -like '*<h2>Brouwerij Test</h2>*<table*<h2>Drankcentrale</h2>*<table*') -and
            (@($Attachment | Where-Object { $_ -like '*bestelvoorstel.xlsx' }).Count -gt 0)
        }
        Should -Invoke -ModuleName PSBar -CommandName Export-PSBarOrderProposal -ParameterFilter { $Format -eq 'Excel' }
    }

    It 'removes the temporary folder of the attachment after sending' {
        $null = Get-TestLines | Send-PSBarOrderProposal

        $exportFolders.Count | Should -BeGreaterThan 0
        foreach ($folder in $exportFolders) {
            Test-Path -Path $folder | Should -BeFalse -Because "$folder is temporary"
        }
    }

    It 'HTML-encodes the values in the table' {
        $null = Get-TestLines | Send-PSBarOrderProposal

        Should -Invoke -ModuleName PSBar -CommandName Send-PSBarMail -Times 1 -Exactly -ParameterFilter {
            ($HtmlBody -like '*Kriek &amp; Co*') -and ($HtmlBody -notlike '*Kriek & Co*')
        }
    }

    It 'sends one mail per supplier, to that supplier, with only its own lines, with -ToSupplier' {
        $results = @(Get-TestLines | Send-PSBarOrderProposal -ToSupplier -Confirm:$false)

        $results.Count | Should -Be 2
        Should -Invoke -ModuleName PSBar -CommandName Send-PSBarMail -Times 2 -Exactly
        Should -Invoke -ModuleName PSBar -CommandName Send-PSBarMail -Times 1 -Exactly -ParameterFilter {
            ($To -eq 'bestel@brouwerij.test') -and ($HtmlBody -like '*Leffe Blond 33cl*') -and ($HtmlBody -notlike '*Spa Blauw*')
        }
        Should -Invoke -ModuleName PSBar -CommandName Send-PSBarMail -Times 1 -Exactly -ParameterFilter {
            ($To -eq 'order@drankcentrale.test') -and ($HtmlBody -like '*Spa Blauw 50cl*') -and ($HtmlBody -notlike '*Leffe*')
        }
    }

    It 'leaves the lines with nothing to order out of the mails to the suppliers' {
        $lines = @(Get-TestLines) + @(New-OrderLine -Supplier 'Wijnhuis' -Email 'wijn@wijnhuis.test' -Product 'Rode wijn' -Packs 0)

        $null = $lines | Send-PSBarOrderProposal -ToSupplier -Confirm:$false

        Should -Invoke -ModuleName PSBar -CommandName Send-PSBarMail -Times 0 -Exactly -ParameterFilter { $To -eq 'wijn@wijnhuis.test' }
    }

    It 'skips a supplier without a mail address with an error, and sends the others' {
        $lines = @(Get-TestLines) + @(New-OrderLine -Supplier 'Zonder Adres' -Email '' -Product 'Chips')

        $results = @($lines | Send-PSBarOrderProposal -ToSupplier -Confirm:$false -ErrorVariable problems -ErrorAction SilentlyContinue)

        $results.Count | Should -Be 2
        @($problems | Where-Object { "$_" -like "*'Zonder Adres' has no mail address*" }).Count | Should -Be 1
    }

    It 'asks for confirmation for the suppliers: ConfirmImpact is High' {
        $binding = (Get-Command -Name Send-PSBarOrderProposal).ScriptBlock.Attributes |
            Where-Object { $_ -is [System.Management.Automation.CmdletBindingAttribute] }

        $binding.SupportsShouldProcess | Should -BeTrue
        $binding.ConfirmImpact | Should -Be 'High'
    }

    It 'sends no mail without lines, only a warning' {
        $results = @(@() | Send-PSBarOrderProposal -WarningVariable warnings -WarningAction SilentlyContinue)

        $results.Count | Should -Be 0
        Should -Invoke -ModuleName PSBar -CommandName Send-PSBarMail -Times 0 -Exactly
        $warnings | Should -BeLike '*no order lines*'
    }

    It 'sends nothing and exports nothing under -WhatIf' {
        $null = Get-TestLines | Send-PSBarOrderProposal -WhatIf
        $null = Get-TestLines | Send-PSBarOrderProposal -ToSupplier -WhatIf

        Should -Invoke -ModuleName PSBar -CommandName Send-PSBarMail -Times 0 -Exactly
        Should -Invoke -ModuleName PSBar -CommandName Export-PSBarOrderProposal -Times 0 -Exactly
    }

    It 'attaches CSV files when ImportExcel is missing, with a warning' {
        Mock -ModuleName PSBar -CommandName Export-PSBarOrderProposal -ParameterFilter { $Format -eq 'Excel' } -MockWith {
            throw 'The module ImportExcel is needed for -Format Excel, but it is not installed.'
        }

        $null = Get-TestLines | Send-PSBarOrderProposal -WarningVariable warnings -WarningAction SilentlyContinue

        Should -Invoke -ModuleName PSBar -CommandName Export-PSBarOrderProposal -ParameterFilter { $Format -eq 'Csv' }
        Should -Invoke -ModuleName PSBar -CommandName Send-PSBarMail -Times 1 -Exactly
        @($warnings | Where-Object { "$_" -like '*CSV instead of Excel*' }).Count | Should -Be 1
    }

    It 'refuses without Mail.To in the configuration' {
        Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith { @{ HostRole = 'Central'; Mail = @{ From = 'psbar@bar.lab' } } }

        { Get-TestLines | Send-PSBarOrderProposal } | Should -Throw -ExpectedMessage '*Mail.To is not set*'
        Should -Invoke -ModuleName PSBar -CommandName Send-PSBarMail -Times 0 -Exactly
    }

    It 'refuses without the Manager role' {
        Mock -ModuleName PSBar -CommandName Assert-PSBarPermission -MockWith { throw 'Access denied: Send-PSBarOrderProposal needs the PSBar role Manager.' }

        { Get-TestLines | Send-PSBarOrderProposal } | Should -Throw -ExpectedMessage '*Manager*'
        Should -Invoke -ModuleName PSBar -CommandName Send-PSBarMail -Times 0 -Exactly
    }
}
