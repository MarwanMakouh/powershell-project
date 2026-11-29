function Test-PSBarAdministrator {
    <#
    .SYNOPSIS
        Returns $true when the current session runs as administrator.

    .DESCRIPTION
        Checks whether the current Windows identity is in the built-in
        Administrators role with elevated rights ("Run as administrator").
        A separate function, so tests can mock it.

    .EXAMPLE
        if (-not (Test-PSBarAdministrator)) { throw 'Run as administrator.' }
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param ()

    $identity  = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object -TypeName Security.Principal.WindowsPrincipal -ArgumentList $identity
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}
