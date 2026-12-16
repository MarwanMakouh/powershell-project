BeforeAll {
    # The scripts outside the module: lab helpers, experiments and the demo.
    # They are not run here (they need Hyper-V, Excel or the lab), but every
    # one of them must at least parse in this PowerShell and stay ASCII.
    # One test per rule, for every script at once: a failing test names the
    # scripts that break the rule.
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    $scripts = @(
        foreach ($folder in 'lab', 'experiments', 'demo') {
            $path = Join-Path -Path $repoRoot -ChildPath $folder
            if (Test-Path -Path $path) {
                Get-ChildItem -Path $path -Filter '*.ps1' -File -Recurse | ForEach-Object {
                    $tokens      = $null
                    $parseErrors = $null
                    $null = [System.Management.Automation.Language.Parser]::ParseFile($_.FullName, [ref]$tokens, [ref]$parseErrors)
                    [PSCustomObject]@{
                        Name        = '{0}/{1}' -f $folder, $_.Name
                        Path        = $_.FullName
                        Tokens      = $tokens
                        ParseErrors = @($parseErrors)
                    }
                }
            }
        }
    )
}

Describe 'Scripts outside the module' {
    It 'finds the scripts in lab, experiments and demo' {
        $scripts.Count | Should -BeGreaterThan 0
    }

    It 'parses every script without errors' {
        $problems = @(foreach ($script in $scripts) {
                foreach ($parseError in $script.ParseErrors) {
                    '{0} line {1}: {2}' -f $script.Name, $parseError.Extent.StartLineNumber, $parseError.Message
                }
            })

        $problems | Should -BeNullOrEmpty
    }

    It 'keeps every script ASCII, because Windows PowerShell 5.1 reads a file without BOM as ANSI' {
        $problems = @(foreach ($script in $scripts) {
                $bytes = [IO.File]::ReadAllBytes($script.Path)
                for ($i = 0; $i -lt $bytes.Length; $i++) {
                    if ($bytes[$i] -gt 127) { '{0} byte {1}' -f $script.Name, $i; break }
                }
            })

        $problems | Should -BeNullOrEmpty -Because 'a non-ASCII character changes meaning in Windows PowerShell 5.1'
    }

    It 'gives every script comment-based help with a synopsis and an example' {
        # The first block comment of the file is its help. Read from the
        # tokens: Get-Help on a script file could check its #Requires lines,
        # and ScriptBlockAst.GetHelpContent() does not see help after
        # #Requires. A *.Common.ps1 file is a library that is dot-sourced;
        # its functions have their own help.
        $problems = @(foreach ($script in ($scripts | Where-Object { $_.Name -notlike '*.Common.ps1' })) {
                $helpBlock = @($script.Tokens | Where-Object { ($_.Kind -eq 'Comment') -and $_.Text.StartsWith('<#') }) | Select-Object -First 1
                if (($null -eq $helpBlock) -or
                    ($helpBlock.Text -notmatch '(?m)^\s*\.SYNOPSIS\s*\r?\n\s*\S') -or
                    ($helpBlock.Text -notmatch '(?m)^\s*\.EXAMPLE\b')) {
                    $script.Name
                }
            })

        $problems | Should -BeNullOrEmpty -Because 'a script needs a <# ... #> help block with .SYNOPSIS and .EXAMPLE'
    }
}
