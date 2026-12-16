function Show-PSBarDashboard {
    <#
    .SYNOPSIS
        Opens the PSBar dashboard: a window with tabs for counting, stock,
        ordering and status.

    .DESCRIPTION
        A WinForms window on top of the PSBar cmdlets: it has no logic of its
        own, it calls the same commands as the console. Works in Windows
        PowerShell 5.1 and in PowerShell 7, on Windows, on the computer itself
        (not in a remote session: there is no desktop to show a window on).

        WinForms needs a single-threaded apartment (STA). When the current
        thread is not STA, the dashboard starts itself again in a new
        powershell.exe or pwsh.exe with -STA, and this call ends.

        Which tabs are shown depends on the roles of the user
        (Test-PSBarPermission) and the HostRole of this host:

          Tellen, Voorraad   on a bar location, for the Teller role
          Voorraad, Bestellen on the central host, for the Manager role
          Status             on the central host, for the Admin role

        The roles are hierarchical, so a Manager also has the tabs of a
        Teller on a bar location, and an Admin those of a Manager. Without
        any tab for this user on this host, a message says so and no window
        opens.

        At the bottom a status bar shows the host and its HostRole, the user,
        the highest role and the last action. An error of a command is shown
        in a message box with an understandable message, never a stack trace,
        and written to the log with Write-PSBarLog. Slow actions run in a
        separate runspace (Invoke-PSBarUiBackground), so the window keeps
        responding.

        Since version 1.5.0 the window appears before any data is read:
          - a pool of background runspaces starts loading the module while
            the window is built (Open-PSBarUiRunspacePool), and is closed
            when the window closes
          - a tab reads its data the first time it is visible, in the
            background, with grey skeleton bars until the data is there

        Returns nothing; the call ends when the window is closed.

    .EXAMPLE
        Show-PSBarDashboard

        Opens the dashboard with the tabs for your roles on this host.

    .EXAMPLE
        powershell.exe -STA -NoProfile -Command "Import-Module PSBar; Show-PSBarDashboard"

        Starts the dashboard from a shortcut or from cmd.exe, in its own
        process.

    .NOTES
        Role:     None is checked to open it; the tabs follow the roles, and
                  every command in a tab checks its own role again.
        Runs on:  The central host or a bar location, on the desktop of the
                  user (not through remoting).
        Changes:  Nothing by itself; only what the user does in a tab.

    .LINK
        about_PSBar
    #>
    [CmdletBinding()]
    param ()

    if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
        throw 'The PSBar dashboard uses WinForms, which only exists on Windows.'
    }
    if ($Host.Name -eq 'ServerRemoteHost') {
        throw ('The dashboard needs the desktop of this computer, and a remote session has none. ' +
               'Log on to the computer and run Show-PSBarDashboard there.')
    }

    # --- WinForms needs an STA thread: otherwise start again with -STA ----------------------
    if (-not (Test-PSBarStaThread)) {
        $executable = 'pwsh.exe'
        if ($PSVersionTable.PSEdition -ne 'Core') { $executable = 'powershell.exe' }
        $executable = Join-Path -Path $PSHOME -ChildPath $executable
        $manifest   = Join-Path -Path $script:PSBarModuleRoot -ChildPath 'PSBar.psd1'
        # -EncodedCommand: no quoting problems with spaces or quotes in the path.
        $command = "Import-Module -Name '{0}'; Show-PSBarDashboard" -f ($manifest -replace "'", "''")
        $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command))
        Write-Verbose "This thread is not STA: starting the dashboard again in $executable -STA."
        # Not Start-Process -WindowStyle Hidden: Windows applies the window state
        # of the start to the FIRST window the new process shows, and that is the
        # dashboard, not the console. The dashboard would run, but invisible.
        # PowerShell hides its own console instead (-WindowStyle Hidden as argument).
        Start-Process -FilePath $executable -ArgumentList '-STA', '-NoProfile', '-WindowStyle', 'Hidden', '-EncodedCommand', $encoded -ErrorAction Stop
        return
    }

    Import-PSBarUiAssembly

    # --- Configuration and roles --------------------------------------------------------------
    try {
        $config   = Get-PSBarConfig -ErrorAction Stop
        $hostRole = [string]$config.HostRole
        $roles    = @('Teller', 'Manager', 'Admin' | Where-Object { Test-PSBarPermission -Role $_ -ErrorAction Stop })
        $tabs     = @(Get-PSBarDashboardTab -HostRole $hostRole -Role $roles -ErrorAction Stop)
    }
    catch {
        Show-PSBarUiError -ErrorRecord $_ -Action 'Het dashboard openen'
        return
    }

    if ($tabs.Count -eq 0) {
        $user = '{0}\{1}' -f [Environment]::UserDomainName, [Environment]::UserName
        Write-PSBarLog -Message "Dashboard: $user has no tab on $env:COMPUTERNAME (HostRole $hostRole, roles: $(if ($roles.Count) { $roles -join ', ' } else { 'none' }))." -Level Warning
        Show-PSBarUiMessage -Icon Warning -Text ("Je hebt geen rol die een tabblad van het dashboard mag zien op $env:COMPUTERNAME " +
            "(een $(if ($hostRole -eq 'Central') { 'centrale host' } else { 'verbruikspunt' })).$([Environment]::NewLine)$([Environment]::NewLine)" +
            'Vraag een beheerder om je toe te voegen aan een PSBar-groep, meld je daarna opnieuw aan en probeer het nog eens.')
        return
    }

    # --- The window -----------------------------------------------------------------------------
    # The background runspaces load the module on another thread while the
    # window is built and drawn (version 1.5.0); closed with the window.
    Open-PSBarUiRunspacePool
    try {
        try {
            $form = New-PSBarDashboardForm -Tab $tabs -HostRole $hostRole -Role $roles -ErrorAction Stop
        }
        catch {
            Show-PSBarUiError -ErrorRecord $_ -Action 'Het dashboard opbouwen'
            return
        }
        Write-PSBarLog -Message "Dashboard opened on $env:COMPUTERNAME with tab(s) $(($tabs | ForEach-Object { $_.Title }) -join ', ')." -Level Info
        Show-PSBarUiForm -Form $form
        Write-PSBarLog -Message 'Dashboard closed.' -Level Info
    }
    finally {
        Close-PSBarUiRunspacePool
    }
}
