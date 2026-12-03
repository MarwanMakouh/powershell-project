# PSScriptAnalyzer settings for PSBar.
#
# Usage (the CI workflow does the same, for each path):
#   Invoke-ScriptAnalyzer -Path .\PSBar\Public -Recurse -Settings .\PSScriptAnalyzerSettings.psd1
#
# Only our own module code is analyzed: PSBar.psd1, PSBar.psm1, Private and
# Public. The lab folder (helper scripts outside the module) and PSBar\vendor
# (third-party modules shipped unchanged, such as PSSQLite) are excluded by
# not passing them to Invoke-ScriptAnalyzer: a settings file cannot exclude
# paths.
@{
    # All default rules. PSAvoidUsingWriteHost is one of them and stays on:
    # the module must not use Write-Host (see CLAUDE.md).
    IncludeDefaultRules = $true
    Severity            = @('Error', 'Warning', 'Information')
    ExcludeRules        = @()

    Rules               = @{
        # The code runs on Windows PowerShell 5.1 (remoting) and PowerShell 7:
        # report syntax that does not work in one of them.
        PSUseCompatibleSyntax = @{
            Enable         = $true
            TargetVersions = @('5.1', '7.0')
        }
    }
}
