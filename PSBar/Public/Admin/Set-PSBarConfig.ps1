function Set-PSBarConfig {
    <#
    .SYNOPSIS
        Changes settings in the PSBar configuration file.

    .DESCRIPTION
        Changes one or more single-value settings in the configuration file
        that Get-PSBarConfig uses: LogLevel, ThrottleLimit,
        ClockSkewThresholdSeconds, DataPath, LogPath and ServiceAccount.

        ServiceAccount (version 1.3.0) switches the account of the nightly
        run, for example from 'BAR\svc-psbar' to the group managed service
        account 'BAR\gmsa-psbar$' and back, without touching the other keys
        such as Mail. Only the file changes; after it, on the central host:
        Register-PSBarTask -Type DailyRun (the task and the rights of the new
        account on this host) and Install-PSBar -Force (the new account on the
        bar locations). See docs/installatie.md.

        The lists Endpoints and Roles, and the other keys, are deliberately
        NOT changed by this cmdlet. Adding or removing an endpoint or changing
        which AD groups grant a role has a much bigger impact; edit those in
        the configuration file itself, then run Get-PSBarConfig -Force.

        Steps:
          1. read the current file
          2. apply the requested changes; values that are already correct are
             skipped
          3. validate the new configuration with Test-PSBarConfig; when it is
             invalid nothing is written
          4. write the new file next to the old one and read it back as a check
          5. copy the old file to <file>.bak and replace it with the new file
          6. refresh the cached configuration

        Comments in the configuration file are not kept when it is written.
        The example file Config\PSBar.config.example.psd1 explains every key.

        Supports -WhatIf (shows what would change) and -Confirm.

    .PARAMETER LogLevel
        Minimum level that is logged: Debug, Info, Warning or Error.

    .PARAMETER ThrottleLimit
        Maximum number of endpoints contacted at the same time (1-100).

    .PARAMETER ClockSkewThresholdSeconds
        Maximum allowed clock difference with an endpoint, in seconds (1-3600).

    .PARAMETER DataPath
        Folder for the SQLite databases. %NAME% environment variables are
        allowed, for example '%ProgramData%\PSBar\data' (use single quotes).

    .PARAMETER LogPath
        Folder for the log files. %NAME% environment variables are allowed.

    .PARAMETER ServiceAccount
        The account of the nightly run, as DOMAIN\name: a user account such as
        'BAR\svc-psbar' or a gMSA with the $ at the end, 'BAR\gmsa-psbar$'.

    .PARAMETER Path
        Configuration file to change. When omitted, the same file as
        Get-PSBarConfig is used. A given path must exist.

    .EXAMPLE
        Set-PSBarConfig -LogLevel Debug -WhatIf

        Shows which file would change and how, without writing anything.

    .EXAMPLE
        Set-PSBarConfig -ServiceAccount 'BAR\gmsa-psbar$'

        Lets the nightly run use the gMSA gmsa-psbar from now on; then run
        Register-PSBarTask -Type DailyRun and Install-PSBar -Force.

    .EXAMPLE
        Set-PSBarConfig -LogLevel Warning -ThrottleLimit 10 -Verbose

        Changes two settings, keeps a backup of the old file and reloads the
        configuration.

    .NOTES
        Role:     None is checked; replacing the file in
                  $env:ProgramData\PSBar normally needs administrator
                  rights.
        Runs on:  The central host or a bar location (only its own file).
        Changes:  The configuration file (the old one is kept as .bak).

        On a bar location the file is written by Install-PSBar, so a
        change made there is lost with the next installation. Change the
        central file instead and run Install-PSBar -Force.

    .LINK
        about_PSBar
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param (
        [ValidateSet('Debug', 'Info', 'Warning', 'Error')]
        [string]$LogLevel,

        [ValidateRange(1, 100)]
        [int]$ThrottleLimit,

        [ValidateRange(1, 3600)]
        [int]$ClockSkewThresholdSeconds,

        [ValidateNotNullOrEmpty()]
        [string]$DataPath,

        [ValidateNotNullOrEmpty()]
        [string]$LogPath,

        [ValidateNotNullOrEmpty()]
        [string]$ServiceAccount,

        [ValidateNotNullOrEmpty()]
        [string]$Path
    )

    $settingNames = @('LogLevel', 'ThrottleLimit', 'ClockSkewThresholdSeconds', 'DataPath', 'LogPath', 'ServiceAccount')
    $requested = @($settingNames | Where-Object { $PSBoundParameters.ContainsKey($_) })
    if ($requested.Count -eq 0) {
        Write-Warning 'No setting given. Use for example: Set-PSBarConfig -LogLevel Debug'
        return
    }

    # --- Which file -----------------------------------------------------------------
    # With -Path there is no fallback: writing to another file than the one
    # asked for would be worse than an error.
    if ($PSBoundParameters.ContainsKey('Path')) {
        if (-not (Test-Path -Path $Path -PathType Leaf)) {
            throw "PSBar configuration file not found: '$Path'."
        }
        $configFile = (Resolve-Path -Path $Path -ErrorAction Stop).ProviderPath
    }
    else {
        $configFile = Resolve-PSBarConfigPath
    }

    # --- Read and change ---------------------------------------------------------------
    # Read the file itself, not the cache: the cache has %NAME% already
    # expanded, and that must not end up in the file.
    try {
        $config = Import-PowerShellDataFile -Path $configFile -ErrorAction Stop
    }
    catch {
        throw "Could not read PSBar configuration file '$configFile': $($_.Exception.Message)"
    }

    $changes = New-Object -TypeName 'System.Collections.Generic.List[string]'
    foreach ($name in $requested) {
        $newValue = $PSBoundParameters[$name]
        $oldValue = $config[$name]
        # -ceq: a path that only differs in case is still a change.
        if ($oldValue -ceq $newValue) {
            Write-Verbose "$name is already '$newValue'."
            continue
        }
        $config[$name] = $newValue
        $changes.Add("${name}: '$oldValue' -> '$newValue'")
    }

    if ($changes.Count -eq 0) {
        Write-Verbose 'Nothing to change.'
        return
    }

    # --- Validate before anything is written ------------------------------------------
    try {
        $null = Test-PSBarConfig -Config $config -ErrorAction Stop
    }
    catch {
        throw "The new configuration is invalid, nothing was written. $($_.Exception.Message)"
    }

    if (-not $PSCmdlet.ShouldProcess($configFile, "Update PSBar configuration ($($changes -join '; '))")) {
        return
    }

    # --- Build the new file content ---------------------------------------------------
    # Fixed key order, the same as in the example file, so the file stays readable.
    $keyOrder = @('HostRole', 'LocationName', 'LocationId', 'DataPath', 'LogPath', 'LogLevel', 'EventLogSource',
                  'ThrottleLimit', 'ClockSkewThresholdSeconds', 'SyncBatchSize', 'StaleSyncHours',
                  'Categories', 'Endpoints', 'Roles', 'ExportPath', 'ScheduleTime', 'ProposalDays', 'BackupRetentionDays',
                  'ActivityLearningRate', 'EndpointSource', 'EndpointGroup', 'ServiceAccount', 'Mail')
    $ordered = [ordered]@{}
    foreach ($key in $keyOrder) {
        if ($config.ContainsKey($key)) { $ordered[$key] = $config[$key] }
    }
    foreach ($key in ($config.Keys | Sort-Object)) {
        if (-not $ordered.Contains($key)) { $ordered[$key] = $config[$key] }
    }

    $newLine = [Environment]::NewLine
    $header = @(
        '# PSBar configuration'
        "# Written by Set-PSBarConfig on $([DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ'))."
        '# Comments are not kept when this file is written. See'
        '# Config\PSBar.config.example.psd1 for an explanation of every key.'
        '# Never put passwords in this file.'
    ) -join $newLine
    $content = $header + $newLine + (ConvertTo-PSBarPsd1 -InputObject $ordered) + $newLine

    # --- Write: temp file, check, backup, replace --------------------------------------
    # -Confirm:$false: the user already confirmed once via ShouldProcess.
    $tempFile   = "$configFile.tmp"
    $backupFile = "$configFile.bak"
    try {
        Set-Content -Path $tempFile -Value $content -Encoding UTF8 -Confirm:$false -ErrorAction Stop

        # Read the new file back: proves it is a valid data file and a valid
        # configuration before it replaces the old one.
        $written = Import-PowerShellDataFile -Path $tempFile -ErrorAction Stop
        $null = Test-PSBarConfig -Config $written -ErrorAction Stop

        Copy-Item -Path $configFile -Destination $backupFile -Force -Confirm:$false -ErrorAction Stop
        Move-Item -Path $tempFile -Destination $configFile -Force -Confirm:$false -ErrorAction Stop
    }
    catch {
        Remove-Item -Path $tempFile -Force -Confirm:$false -ErrorAction SilentlyContinue
        throw "Could not write PSBar configuration file '$configFile', the file was not changed: $($_.Exception.Message)"
    }
    Write-Verbose "Updated $configFile ($($changes -join '; ')). Backup: $backupFile"

    # --- Refresh the cache ------------------------------------------------------------
    try {
        $null = Get-PSBarConfig -Path $configFile -Force -ErrorAction Stop
    }
    catch {
        throw "The configuration was written, but reloading it failed: $($_.Exception.Message)"
    }
}
