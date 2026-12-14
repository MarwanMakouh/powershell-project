function Get-PSBarShortcutDefinition {
    <#
    .SYNOPSIS
        Returns how the start menu shortcut of the dashboard must look on a host.

    .DESCRIPTION
        One place for the shortcut, used by Install-PSBar (bar locations),
        Initialize-PSBarCentral (the central host) and the desired state
        resource StartMenuShortcut:

          HostRole  Name           For
          Endpoint  PSBar Tellen   the bar employee behind the counter
          Central   PSBar Beheer   the manager and the administrator

        Both start powershell.exe -NoProfile -WindowStyle Hidden -Command
        "Show-PSBarDashboard": Windows PowerShell 5.1, which is on every
        Windows Server and starts in STA, loads PSBar for all users by name,
        and the console window is hidden so only the dashboard is seen.

        Returns a hashtable with Name, Program (the file name of the program,
        found on the host in its own Windows folder), Arguments and
        Description.

    .PARAMETER HostRole
        Endpoint or Central.

    .EXAMPLE
        (Get-PSBarShortcutDefinition -HostRole Endpoint).Name

        Returns 'PSBar Tellen'.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateSet('Endpoint', 'Central')]
        [string]$HostRole
    )

    $name = 'PSBar Tellen'
    $description = 'PSBar: stock count and deliveries of this bar location'
    if ($HostRole -eq 'Central') {
        $name = 'PSBar Beheer'
        $description = 'PSBar: stock, order proposal and status of every bar location'
    }
    @{
        Name        = $name
        Program     = 'powershell.exe'
        Arguments   = '-NoProfile -WindowStyle Hidden -Command "Show-PSBarDashboard"'
        Description = $description
    }
}
