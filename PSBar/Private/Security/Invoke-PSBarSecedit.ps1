function Invoke-PSBarSecedit {
    <#
    .SYNOPSIS
        Runs secedit.exe and returns its exit code.

    .DESCRIPTION
        A thin wrapper around %SystemRoot%\System32\secedit.exe, the Windows
        tool for the local security policy. It exists so the tests can mock
        secedit (an .exe cannot be mocked); Grant-PSBarBatchLogonRight uses it.
        The output of secedit is not returned, only its exit code (0 = success).

    .PARAMETER ArgumentList
        The arguments for secedit, for example '/export', '/cfg', 'C:\Temp\x.inf'.

    .EXAMPLE
        Invoke-PSBarSecedit -ArgumentList '/export', '/cfg', 'C:\Temp\rights.inf', '/areas', 'USER_RIGHTS'
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string[]]$ArgumentList
    )

    $exe = Join-Path -Path $env:SystemRoot -ChildPath 'System32\secedit.exe'
    $null = & $exe @ArgumentList
    [int]$LASTEXITCODE
}
