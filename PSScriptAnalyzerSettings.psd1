# PSScriptAnalyzer settings for PSBar.
#
# Usage (also in the CI workflow):
#   Invoke-ScriptAnalyzer -Path .\PSBar -Recurse -Settings .\PSScriptAnalyzerSettings.psd1
#
# Only the module folder PSBar is analyzed. The lab folder (helper scripts
# outside the module) is excluded by not passing it to Invoke-ScriptAnalyzer:
# a settings file cannot exclude paths.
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
