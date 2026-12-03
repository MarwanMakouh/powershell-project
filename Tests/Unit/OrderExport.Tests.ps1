BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

    # Text with accents, made with [char] so this file stays ASCII: Windows
    # PowerShell 5.1 reads a .ps1 without a BOM in the ANSI code page.
    $eAcute    = [char]0x00E9
    $eAcuteCap = [char]0x00C9
    $brasserie = "Brasserie ${eAcuteCap}l${eAcute}gant"
    $rose      = "Ros$eAcute Wijn 75cl"
    $today     = [DateTime]::UtcNow.ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)

    # An order line as Get-PSBarOrderProposal returns it.
    function New-OrderLine {
        param ([string]$Supplier, [string]$Location, [string]$Product, [int]$Packs, [int]$PackSize = 24, $AvgPerDay = 4.5)
        [PSCustomObject]@{
            PSTypeName    = 'PSBar.OrderLine'
            Location      = $Location
            Supplier      = $Supplier
            Product       = $Product
            CurrentStock  = 10
            AvgPerDay     = $AvgPerDay
            TargetStock   = 60
            PackSize      = $PackSize
            Packs         = $Packs
            OrderQuantity = $Packs * $PackSize
            Reason        = 'Consumption'
        }
    }

    # Three lines of two suppliers, not in order.
    function Get-TestLines {
        New-OrderLine -Supplier 'Drankcentrale' -Location 'Cafetaria' -Product 'Spa Blauw 50cl' -Packs 2 -PackSize 6
        New-OrderLine -Supplier $brasserie -Location 'Cafetaria' -Product $rose -Packs 1 -PackSize 6
        New-OrderLine -Supplier 'Drankcentrale' -Location 'Afdelingsbar' -Product 'Coca-Cola 33cl' -Packs 3
    }

    # Export-Excel comes from ImportExcel, which the CI does not have. Pester
    # can only mock a command that exists, so a stub stands in for it.
    $script:excelStub = $false
    if (-not (Get-Command -Name Export-Excel -ErrorAction SilentlyContinue)) {
        function global:Export-Excel {
            [CmdletBinding()]
            param ($Path, $WorksheetName, $InputObject, $Title, [switch]$TitleBold, [switch]$AutoSize, [switch]$BoldTopRow, [int[]]$FreezePane)
        }
        $script:excelStub = $true
    }
}

AfterAll {
    if ($script:excelStub) { Remove-Item -Path Function:\Export-Excel -ErrorAction SilentlyContinue }
}

Describe 'Export-PSBarOrderProposal' {
    BeforeEach {
        Mock -ModuleName PSBar -CommandName Write-PSBarLog -MockWith { }
        $folder = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString())
    }

    Context 'CSV' {
        It 'writes one file per supplier, separated by semicolons, and returns them' {
            $files = @(Get-TestLines | Export-PSBarOrderProposal -Path $folder -Format Csv)

            $files.Count | Should -Be 2
            $files[0] | Should -BeOfType [System.IO.FileInfo]
            @(Get-ChildItem -Path $folder -Filter '*.csv').Count | Should -Be 2
            Test-Path -Path (Join-Path -Path $folder -ChildPath "bestelvoorstel_Drankcentrale_$today.csv") | Should -BeTrue
            Test-Path -Path (Join-Path -Path $folder -ChildPath "bestelvoorstel_Brasserie_${eAcuteCap}l${eAcute}gant_$today.csv") | Should -BeTrue

            $header = (Get-Content -Path (Join-Path -Path $folder -ChildPath "bestelvoorstel_Drankcentrale_$today.csv") -TotalCount 1)
            $header | Should -BeLike '"Supplier";"Location";"Product";*'
        }

        It 'writes UTF-8 with a BOM, so the accents are right after reading the file back' {
            $null = Get-TestLines | Export-PSBarOrderProposal -Path $folder -Format Csv
            $file = Join-Path -Path $folder -ChildPath "bestelvoorstel_Brasserie_${eAcuteCap}l${eAcute}gant_$today.csv"

            $bytes = [IO.File]::ReadAllBytes($file)
            # The UTF-8 byte order mark: EF BB BF.
            ($bytes[0..2] -join ',') | Should -Be '239,187,191'

            $rows = @(Import-Csv -Path $file -Delimiter ';' -Encoding UTF8)
            $rows.Count | Should -Be 1
            $rows[0].Product | Should -Be $rose
            $rows[0].Supplier | Should -Be $brasserie
            $rows[0].OrderQuantity | Should -Be '6'
        }

        It 'puts only the lines of that supplier in a file, sorted by location and product' {
            $null = Get-TestLines | Export-PSBarOrderProposal -Path $folder -Format Csv

            $rows = @(Import-Csv -Path (Join-Path -Path $folder -ChildPath "bestelvoorstel_Drankcentrale_$today.csv") -Delimiter ';' -Encoding UTF8)
            $rows.Count | Should -Be 2
            $rows[0].Location | Should -Be 'Afdelingsbar'
            $rows[1].Location | Should -Be 'Cafetaria'
        }

        It 'uses another separator with -Delimiter' {
            $null = Get-TestLines | Export-PSBarOrderProposal -Path $folder -Format Csv -Delimiter ','

            $header = Get-Content -Path (Join-Path -Path $folder -ChildPath "bestelvoorstel_Drankcentrale_$today.csv") -TotalCount 1
            $header | Should -BeLike '"Supplier","Location",*'
        }

        It 'does not replace an existing file without -Force' {
            $null = New-Item -Path $folder -ItemType Directory
            $existing = Join-Path -Path $folder -ChildPath "bestelvoorstel_Drankcentrale_$today.csv"
            Set-Content -Path $existing -Value 'old content'

            $files = @(Get-TestLines | Export-PSBarOrderProposal -Path $folder -Format Csv -ErrorVariable problems -ErrorAction SilentlyContinue)

            Get-Content -Path $existing | Should -Be 'old content'
            @($problems | Where-Object { "$_" -like '*exists already*-Force*' }).Count | Should -Be 1
            # The other supplier is still written.
            $files.Count | Should -Be 1
        }

        It 'replaces an existing file with -Force' {
            $null = New-Item -Path $folder -ItemType Directory
            $existing = Join-Path -Path $folder -ChildPath "bestelvoorstel_Drankcentrale_$today.csv"
            Set-Content -Path $existing -Value 'old content'

            $files = @(Get-TestLines | Export-PSBarOrderProposal -Path $folder -Format Csv -Force)

            $files.Count | Should -Be 2
            (Get-Content -Path $existing -TotalCount 1) | Should -BeLike '"Supplier";*'
        }

        It 'writes nothing under -WhatIf' {
            $files = @(Get-TestLines | Export-PSBarOrderProposal -Path $folder -Format Csv -WhatIf)

            $files.Count | Should -Be 0
            Test-Path -Path $folder | Should -BeFalse
        }

        It 'writes to ExportPath of the configuration without -Path' {
            Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith { @{ ExportPath = $folder } }

            $files = @(Get-TestLines | Export-PSBarOrderProposal -Format Csv)

            $files.Count | Should -Be 2
            @(Get-ChildItem -Path $folder -Filter '*.csv').Count | Should -Be 2
        }

        It 'refuses input that is not an order line' {
            { [PSCustomObject]@{ Name = 'x' } | Export-PSBarOrderProposal -Path $folder -Format Csv -ErrorAction Stop } |
                Should -Throw -ExpectedMessage '*not an order line*'
        }
    }

    Context 'Excel' {
        It 'writes one worksheet per supplier with Export-Excel, with a total row' {
            Mock -ModuleName PSBar -CommandName Get-Module -MockWith { [PSCustomObject]@{ Name = 'ImportExcel'; Version = [version]'7.8.10' } }
            Mock -ModuleName PSBar -CommandName Import-Module -MockWith { }
            Mock -ModuleName PSBar -CommandName Export-Excel -MockWith { }

            $files = @(Get-TestLines | Export-PSBarOrderProposal -Path $folder)

            Should -Invoke -ModuleName PSBar -CommandName Export-Excel -Times 2 -Exactly
            Should -Invoke -ModuleName PSBar -CommandName Export-Excel -Times 1 -Exactly -ParameterFilter {
                ($WorksheetName -eq 'Drankcentrale') -and ($Title -like "*Drankcentrale*$today*") -and
                (@($InputObject).Count -eq 3) -and (@($InputObject)[-1].Location -eq 'Total packs') -and (@($InputObject)[-1].Packs -eq 5)
            }
            Should -Invoke -ModuleName PSBar -CommandName Export-Excel -Times 2 -Exactly -ParameterFilter {
                $AutoSize -and ((@($FreezePane) -join ',') -eq '3,1') -and ($Path -like "*bestelvoorstel_$today.xlsx")
            }
            $files.Count | Should -Be 1
            $files[0].Name | Should -Be "bestelvoorstel_$today.xlsx"
        }

        It 'gives a clear error without ImportExcel, and suggests -Format Csv' {
            Mock -ModuleName PSBar -CommandName Get-Module -MockWith { }
            Mock -ModuleName PSBar -CommandName Export-Excel -MockWith { }

            { Get-TestLines | Export-PSBarOrderProposal -Path $folder -Format Excel } |
                Should -Throw -ExpectedMessage '*ImportExcel*Install-Module -Name ImportExcel*-Format Csv*'
            Should -Invoke -ModuleName PSBar -CommandName Export-Excel -Times 0 -Exactly
            Test-Path -Path $folder | Should -BeFalse
        }
    }
}
