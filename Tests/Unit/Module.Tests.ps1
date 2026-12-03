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

    It 'has comment-based help with a synopsis and at least one example' {
        $tokens      = $null
        $parseErrors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$parseErrors)
        $functionAst = $ast.Find({
                param ($node)
                ($node -is [System.Management.Automation.Language.FunctionDefinitionAst]) -and ($node.Name -eq $Name)
            }, $true)

        $functionAst | Should -Not -BeNullOrEmpty -Because "$Path must define the function $Name"
        $help = $functionAst.GetHelpContent()
        $help | Should -Not -BeNullOrEmpty
        $help.Synopsis | Should -Not -BeNullOrEmpty
        $help.Examples.Count | Should -BeGreaterThan 0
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
