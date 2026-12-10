BeforeDiscovery {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    $publicFunctions = @(
        Get-ChildItem -Path (Join-Path -Path $repoRoot -ChildPath 'PSBar\Public') -Filter '*.ps1' -File -Recurse |
            ForEach-Object { @{ Name = $_.BaseName; Path = $_.FullName } }
    )
}

BeforeAll {
    $repoRoot     = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    $manifestPath = Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1'
    $manifest     = Import-PowerShellDataFile -Path $manifestPath
    $publicNames  = @(
        Get-ChildItem -Path (Join-Path -Path $repoRoot -ChildPath 'PSBar\Public') -Filter '*.ps1' -File -Recurse |
            ForEach-Object { $_.BaseName }
    )
}

Describe 'PSBar module' {
    It 'has a valid manifest' {
        { Test-ModuleManifest -Path $manifestPath -ErrorAction Stop } | Should -Not -Throw
    }

    It 'lists every file in Public in FunctionsToExport' {
        foreach ($name in $publicNames) {
            $manifest.FunctionsToExport | Should -Contain $name -Because "PSBar\Public contains $name.ps1"
        }
    }

    It 'has a file in Public for every name in FunctionsToExport' {
        foreach ($name in $manifest.FunctionsToExport) {
            $publicNames | Should -Contain $name -Because "FunctionsToExport lists $name"
        }
    }

    It 'does not use wildcards in the export lists' {
        foreach ($key in 'FunctionsToExport', 'CmdletsToExport', 'VariablesToExport', 'AliasesToExport') {
            @($manifest[$key]) -join ',' | Should -Not -BeLike '*`**' -Because "$key must be an explicit list"
        }
    }

    It 'has the about_PSBar help topic, readable with Get-Help' {
        $topicPath = Join-Path -Path $repoRoot -ChildPath 'PSBar\en-US\about_PSBar.help.txt'
        Test-Path -Path $topicPath -PathType Leaf | Should -BeTrue

        # Installed, PSBar is in a folder of PSModulePath, where Get-Help
        # looks for about topics. The repository folder plays that role here,
        # and only that folder: on a computer where PSBar is installed too (the
        # central host of the lab), Get-Help would find two about_PSBar topics
        # and show a list of them instead of the text.
        $savedModulePath = $env:PSModulePath
        try {
            $env:PSModulePath = $repoRoot
            Import-Module -Name $manifestPath -Force -ErrorAction Stop
            $help = Get-Help -Name about_PSBar -ErrorAction Stop
        }
        finally {
            $env:PSModulePath = $savedModulePath
        }
        $text = $help | Out-String

        $text | Should -BeLike '*TOPIC*about_PSBar*'
        foreach ($section in 'THE ROLES', 'THE TWO DATA FLOWS', 'THE MAIN COMMANDS PER ROLE') {
            $text | Should -BeLike "*$section*" -Because "about_PSBar explains $section"
        }
    }

    It 'names only existing PSBar commands in about_PSBar' {
        $text  = Get-Content -Path (Join-Path -Path $repoRoot -ChildPath 'PSBar\en-US\about_PSBar.help.txt') -Raw
        $named = @([regex]::Matches($text, '\b[A-Z][a-z]+-PSBar[A-Za-z]*\b') | ForEach-Object { $_.Value } | Sort-Object -Unique)

        $named.Count | Should -BeGreaterThan 0
        foreach ($command in $named) {
            $manifest.FunctionsToExport | Should -Contain $command -Because "about_PSBar names $command"
        }
    }

    It 'imports and exports exactly the listed functions' {
        Import-Module -Name $manifestPath -Force -ErrorAction Stop
        $exported = @((Get-Module -Name PSBar).ExportedFunctions.Keys | Sort-Object)
        ($exported -join ',') | Should -Be ((@($manifest.FunctionsToExport) | Sort-Object) -join ',')
    }
}

Describe 'Public function <Name>' -ForEach $publicFunctions {
    It 'uses an approved verb' {
        $verb = ($Name -split '-')[0]
        (Get-Verb).Verb | Should -Contain $verb
    }

    Context 'comment-based help' {
        BeforeAll {
            $tokens      = $null
            $parseErrors = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$parseErrors)
            $functionAst = $ast.Find({
                    param ($node)
                    ($node -is [System.Management.Automation.Language.FunctionDefinitionAst]) -and ($node.Name -eq $Name)
                }, $true)
            # Read from the source, without importing the module: the same
            # help that Get-Help shows.
            $help = $null
            if ($null -ne $functionAst) { $help = $functionAst.GetHelpContent() }
        }

        It 'has comment-based help with a synopsis and a description' {
            $functionAst | Should -Not -BeNullOrEmpty -Because "$Path must define the function $Name"
            $help | Should -Not -BeNullOrEmpty
            $help.Synopsis | Should -Not -BeNullOrEmpty
            $help.Description | Should -Not -BeNullOrEmpty
        }

        It 'has a description for every parameter' {
            $parameters = @()
            if ($null -ne $functionAst.Body.ParamBlock) {
                $parameters = @($functionAst.Body.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath })
            }
            # GetHelpContent stores the names of .PARAMETER in capitals;
            # compare without case, as PowerShell does with parameter names.
            $described = @{}
            foreach ($key in $help.Parameters.Keys) {
                if (-not [string]::IsNullOrWhiteSpace($help.Parameters[$key])) { $described[$key.ToUpperInvariant()] = $true }
            }
            $missing = @($parameters | Where-Object { -not $described.ContainsKey($_.ToUpperInvariant()) })

            $missing | Should -BeNullOrEmpty -Because "every parameter of $Name needs a .PARAMETER description"
        }

        It 'has no .PARAMETER description for a parameter that does not exist' {
            $parameters = @()
            if ($null -ne $functionAst.Body.ParamBlock) {
                $parameters = @($functionAst.Body.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath.ToUpperInvariant() })
            }
            $unknown = @($help.Parameters.Keys | Where-Object { $parameters -notcontains $_.ToUpperInvariant() })

            $unknown | Should -BeNullOrEmpty -Because "a .PARAMETER of $Name must match a parameter (a renamed parameter keeps an old description)"
        }

        It 'has at least two examples' {
            $help.Examples.Count | Should -BeGreaterOrEqual 2 -Because "$Name needs at least two .EXAMPLE sections"
        }
    }
}

Describe 'Shipped PSSQLite' {
    BeforeAll {
        Import-Module -Name $manifestPath -Force
    }

    It 'is in PSBar\vendor in the folder structure of Save-Module' {
        $vendorManifest = Join-Path -Path $repoRoot -ChildPath 'PSBar\vendor\PSSQLite\1.1.0\PSSQLite.psd1'
        Test-Path -Path $vendorManifest -PathType Leaf | Should -BeTrue
        (Import-PowerShellDataFile -Path $vendorManifest).ModuleVersion | Should -Be '1.1.0'
    }

    It 'ships the MIT license text of PSSQLite' {
        $license = Join-Path -Path $repoRoot -ChildPath 'PSBar\vendor\PSSQLite\LICENSE'
        Test-Path -Path $license -PathType Leaf | Should -BeTrue
        $text = Get-Content -Path $license -Raw
        $text | Should -BeLike '*MIT License*'
        $text | Should -BeLike '*Copyright (c)*Warren*'
    }

    It 'is loaded from PSBar\vendor, not from an installed module' {
        InModuleScope PSBar {
            $script:PSBarSqliteAvailable | Should -BeTrue
            $command = Get-Command -Name Invoke-SqliteQuery -ErrorAction Stop
            $command.Module.ModuleBase | Should -BeLike '*vendor*PSSQLite*1.1.0'
        }
    }
}
