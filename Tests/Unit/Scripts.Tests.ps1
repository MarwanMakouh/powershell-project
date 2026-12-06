BeforeDiscovery {
    # The scripts outside the module: lab helpers, experiments and the demo.
    # They are not run here (they need Hyper-V, Excel or the lab), but every
    # one of them must at least parse in this PowerShell and stay ASCII.
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    $scripts = @(
        foreach ($folder in 'lab', 'experiments', 'demo') {
            $path = Join-Path -Path $repoRoot -ChildPath $folder
            if (Test-Path -Path $path) {
                Get-ChildItem -Path $path -Filter '*.ps1' -File -Recurse |
                    ForEach-Object { @{ Name = ('{0}/{1}' -f $folder, $_.Name); Path = $_.FullName } }
            }
        }
    )
}

Describe 'Script <Name>' -ForEach $scripts {
    It 'parses without errors' {
        $tokens      = $null
        $parseErrors = $null
        $null = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$parseErrors)

        @($parseErrors | ForEach-Object { 'line {0}: {1}' -f $_.Extent.StartLineNumber, $_.Message }) | Should -BeNullOrEmpty
    }

    It 'contains only ASCII characters, because Windows PowerShell 5.1 reads a file without BOM as ANSI' {
        $bytes = [IO.File]::ReadAllBytes($Path)
        $firstNonAscii = -1
        for ($i = 0; $i -lt $bytes.Length; $i++) {
            if ($bytes[$i] -gt 127) { $firstNonAscii = $i; break }
        }

        $firstNonAscii | Should -Be -1 -Because 'a non-ASCII character changes meaning in Windows PowerShell 5.1'
    }

    It 'has comment-based help with a synopsis and an example' -Skip:($Name -like '*.Common.ps1') {
        # The first block comment of the file is its help. Read from the
        # tokens: Get-Help on a script file could check its #Requires lines,
        # and ScriptBlockAst.GetHelpContent() does not see help after
        # #Requires. A *.Common.ps1 file is a library that is dot-sourced;
        # its functions have their own help.
        $tokens      = $null
        $parseErrors = $null
        $null = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$parseErrors)
        $helpBlock = @($tokens | Where-Object { ($_.Kind -eq 'Comment') -and $_.Text.StartsWith('<#') }) | Select-Object -First 1

        $helpBlock | Should -Not -BeNullOrEmpty -Because 'the script needs a <# ... #> help block'
        $helpBlock.Text | Should -Match '(?m)^\s*\.SYNOPSIS\s*\r?\n\s*\S'
        $helpBlock.Text | Should -Match '(?m)^\s*\.EXAMPLE\b'
    }
}
