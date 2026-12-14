function Install-PSBar {
    <#
    .SYNOPSIS
        Installs or upgrades PSBar on the bar locations, from the central host.

    .DESCRIPTION
        Runs on the central host and needs the Admin role. For every host:

          1. Test-PSBarPrerequisite. A host that is not ready gets status
             'NotReady' with its problems; the other hosts go on.
          2. Compares the installed PSBar version with the version of this
             module. Equal and no -Force: status 'UpToDate', nothing is done.
             A newer version on the host is not replaced without -Force.
          3. Makes sure the central database has a Location row for the host
             (Register-PSBarLocation) and takes its Id, so a host that is
             installed again keeps its LocationId.
          4. Opens a PSSession and copies with Copy-Item -ToSession:
               - PSSQLite (from PSBar\vendor) to
                 $env:ProgramFiles\WindowsPowerShell\Modules\PSSQLite\<version>,
                 when that version is not there yet
               - PSBar to ...\Modules\PSBar\<version>
             Everything is copied to a staging folder first and moved into
             place at the end, so a failed copy never leaves half a version
             that Import-Module would pick. Other versions stay, so going back
             to the previous version stays possible.
             A copy that breaks off (for example a host that is short on
             memory) is tried once more after 10 seconds, with a new session
             when the old one is broken.
          5. Writes the configuration of the endpoint (HostRole Endpoint, its
             LocationName and LocationId; the rest from the central
             configuration) to $env:ProgramData\PSBar\PSBar.config.psd1 on the
             host, keeping the old file as .bak.
          6. On the host: Register-PSBarEventSource, Initialize-PSBarDatabase,
             and Import-PSBarCatalog with the catalog of Get-PSBarCatalog for
             this location. When the configuration has a ServiceAccount, that
             account becomes a member of the local group Remote Management
             Users and gets Modify rights on DataPath and LogPath
             (Grant-PSBarServiceAccess). It does not become an administrator.
             The AD groups of the roles (Roles in the configuration) also get
             Modify on DataPath and LogPath (Grant-PSBarRoleAccess, version
             1.4.0): a bar employee saves counts and deliveries in the local
             database under his own account.
             Then Register-PSBarTask -Type Maintenance registers (or updates)
             the nightly maintenance of the host, as SYSTEM. Last (version
             1.4.0), the start menu of all users gets the shortcut
             'PSBar Tellen' to the dashboard (Set-PSBarStartMenuShortcut); a
             shortcut that cannot be made is mentioned in the message, but
             does not fail the installation.
          7. Closes the sessions, also after an error.

        A host that fails never stops the others. Every step is logged with
        Write-PSBarLog. Running it again is safe: every step is idempotent.

        Returns one object per host with HostName, Status (Installed,
        Upgraded, UpToDate, NotReady or Failed), PreviousVersion, Version,
        DurationSeconds and Message. Under -WhatIf, or when a host is not
        confirmed, that host returns no object.

        Known limitations:
          - Copy-Item -ToSession works per session, so the copy step runs one
            host after the other. The checks (step 1), opening the sessions
            and the steps on the hosts (5 and 6) run in parallel, up to
            -ThrottleLimit hosts at the same time.
          - The hosts that go all the way finish together, at the end of the
            parallel step, so their DurationSeconds are close to each other.
          - There is no automatic rollback when step 5 or 6 fails after the
            copy: the new version stays installed and the host gets status
            'Failed'. Fix the cause and run Install-PSBar again.

    .PARAMETER ComputerName
        Hosts to install. Default: every bar location of
        Get-PSBarEndpointList (Endpoints in the configuration, or the AD
        group EndpointGroup). A host must be in that list, because its
        LocationName comes from there.

    .PARAMETER Credential
        Account for the remote sessions. When omitted, the current account is
        used. On the host it needs administrator rights and the Admin role.

    .PARAMETER ThrottleLimit
        Maximum number of hosts contacted at the same time (1-100). Default:
        ThrottleLimit from the configuration.

    .PARAMETER Force
        Install also when the same version is installed already, or when the
        host has a newer version (going back to this version).

    .EXAMPLE
        Install-PSBar -WhatIf

        Checks every endpoint and shows on which hosts PSBar would be
        installed, without changing anything.

    .EXAMPLE
        Install-PSBar | Format-Table HostName, Status, PreviousVersion, Version, DurationSeconds

        Installs or upgrades PSBar on every endpoint of the configuration.

    .EXAMPLE
        Install-PSBar -ComputerName PSBAR-CAFE -Force -Verbose

        Installs the current version on PSBAR-CAFE again, also when it is
        installed already.

    .NOTES
        Role:     Admin, and administrator rights on the bar locations.
        Runs on:  The central host.
        Changes:  The module, the configuration, the database, the service
                  account rights and the Maintenance task on the bar
                  locations.

        Older PSBar versions stay in the Modules folder of the bar
        location, so going back stays possible. Remove them by hand when
        they are no longer needed.

    .LINK
        about_PSBar
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType('PSBar.InstallResult')]
    param (
        [ValidateNotNullOrEmpty()]
        [string[]]$ComputerName,

        [ValidateNotNull()]
        [pscredential]$Credential,

        [ValidateRange(1, 100)]
        [int]$ThrottleLimit,

        [switch]$Force
    )

    # --- Conditions -------------------------------------------------------------------
    Assert-PSBarHostRole -HostRole Central -Reason 'PSBar is deployed from the central host.'
    Assert-PSBarPermission -Role Admin

    # --- What is installed: this module and the shipped PSSQLite ---------------------------
    $moduleRoot = $script:PSBarModuleRoot
    try {
        $version = [version](Import-PowerShellDataFile -Path (Join-Path -Path $moduleRoot -ChildPath 'PSBar.psd1') -ErrorAction Stop).ModuleVersion
    }
    catch {
        throw "Could not read the version of PSBar from its manifest: $($_.Exception.Message)"
    }
    $versionText = $version.ToString()

    $sqliteFolder = Get-ChildItem -Path (Join-Path -Path $moduleRoot -ChildPath 'vendor\PSSQLite') -Directory -ErrorAction SilentlyContinue |
        Where-Object { ($_.Name -as [version]) -and (Test-Path -Path (Join-Path -Path $_.FullName -ChildPath 'PSSQLite.psd1') -PathType Leaf) } |
        Sort-Object -Property { [version]$_.Name } -Descending |
        Select-Object -First 1
    if ($null -eq $sqliteFolder) {
        throw "PSSQLite was not found in $(Join-Path -Path $moduleRoot -ChildPath 'vendor\PSSQLite'). It is installed on the hosts from there."
    }
    $sqliteVersion = $sqliteFolder.Name
    $sqliteItems   = @(Get-ChildItem -Path $sqliteFolder.FullName -Force -ErrorAction Stop | ForEach-Object { $_.FullName })
    # The MIT license asks to ship its text with every copy of PSSQLite.
    $sqliteLicense = Join-Path -Path $sqliteFolder.Parent.FullName -ChildPath 'LICENSE'
    if (Test-Path -Path $sqliteLicense -PathType Leaf) {
        $sqliteItems += $sqliteLicense
    }
    # Not copied: vendor (PSSQLite goes to its own module folder) and the demo
    # files (Data\demo, removed on the host after the copy).
    $psbarItems    = @(Get-ChildItem -Path $moduleRoot -Force -ErrorAction Stop |
                       Where-Object { $_.Name -ne 'vendor' } | ForEach-Object { $_.FullName })

    # --- The central configuration, as written in the file ------------------------------------
    # Not the cache: there %ProgramData% is already expanded for this host.
    try {
        $centralConfig = Import-PowerShellDataFile -Path (Resolve-PSBarConfigPath) -ErrorAction Stop
    }
    catch {
        throw "Could not read the central configuration: $($_.Exception.Message)"
    }
    # The bar locations: Endpoints of the file, or the AD group (EndpointSource).
    $endpointList = @(Get-PSBarEndpointList -Config $centralConfig -ErrorAction Stop)
    $locationNames = @{}    # case-insensitive: HostName -> LocationName
    foreach ($endpoint in $endpointList) {
        $locationNames[[string]$endpoint.HostName] = [string]$endpoint.LocationName
    }

    if (-not $PSBoundParameters.ContainsKey('ComputerName')) {
        $ComputerName = @($endpointList | ForEach-Object { [string]$_.HostName })
        if ($ComputerName.Count -eq 0) {
            Write-Warning 'There are no endpoints in the configuration (Endpoints, or the AD group of EndpointGroup), so there is nothing to install.'
            return
        }
    }
    if (-not $PSBoundParameters.ContainsKey('ThrottleLimit')) {
        $ThrottleLimit = [int]$centralConfig.ThrottleLimit
        if ($ThrottleLimit -lt 1) { $ThrottleLimit = 5 }
    }
    $credentialParameter = @{}
    if ($PSBoundParameters.ContainsKey('Credential')) {
        $credentialParameter['Credential'] = $Credential
    }

    # --- One state per host, in the order given ------------------------------------------------
    $hosts = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $state = @{}
    foreach ($name in $ComputerName) {
        $hostName = $name.Trim()
        if ([string]::IsNullOrEmpty($hostName) -or $state.ContainsKey($hostName)) { continue }
        $hosts.Add($hostName)
        $state[$hostName] = @{
            Status          = $null     # stays $null for a host that is skipped (-WhatIf, not confirmed)
            Done            = $false
            PreviousVersion = $null
            Message         = ''
            Stopwatch       = [Diagnostics.Stopwatch]::StartNew()
        }
    }

    # Ends the work for one host: its status and message are final.
    $complete = {
        param ($HostName, $Status, $Message)
        $entry = $state[$HostName]
        $entry.Status  = $Status
        $entry.Message = $Message
        $entry.Done    = $true
        $entry.Stopwatch.Stop()
        $level = 'Info'
        if ($Status -eq 'Failed') { $level = 'Error' }
        Write-PSBarLog -Message "Install-PSBar ${HostName}: $Status. $Message" -Level $level
    }
    $active = { @($hosts | Where-Object { -not $state[$_].Done }) }

    foreach ($hostName in $hosts) {
        if (-not $locationNames.ContainsKey($hostName)) {
            & $complete $hostName 'Failed' "$hostName is not listed in Endpoints in the configuration (or in the AD group of EndpointGroup), so its LocationName is unknown. Add it there first."
        }
    }

    $localCatalogFiles = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $sessions = @{}
    try {
        # --- 1. Prerequisites, in parallel ----------------------------------------------------
        $candidates = & $active
        if ($candidates.Count -gt 0) {
            Write-PSBarLog -Message "Install-PSBar: checking prerequisites on $($candidates -join ', ')." -Level Info
            try {
                $checks = @(Test-PSBarPrerequisite -ComputerName $candidates -ThrottleLimit $ThrottleLimit @credentialParameter -ErrorAction Stop)
            }
            catch {
                $checks = @()
                foreach ($hostName in $candidates) {
                    & $complete $hostName 'Failed' "The prerequisite check failed: $($_.Exception.Message)"
                }
            }
            foreach ($check in $checks) {
                $hostName = [string]$check.HostName
                if (-not $state.ContainsKey($hostName) -or $state[$hostName].Done) { continue }
                $state[$hostName].PreviousVersion = $check.InstalledVersion
                if (-not $check.Ready) {
                    & $complete $hostName 'NotReady' (@($check.Problems) -join ' ')
                }
            }
        }

        # --- 2. Versions ------------------------------------------------------------------------
        foreach ($hostName in (& $active)) {
            $installed = $state[$hostName].PreviousVersion -as [version]
            if (($null -ne $installed) -and ($installed -eq $version) -and -not $Force) {
                & $complete $hostName 'UpToDate' "PSBar $versionText is installed already. Use -Force to install it again."
            }
            elseif (($null -ne $installed) -and ($installed -gt $version) -and -not $Force) {
                & $complete $hostName 'Failed' ("$hostName has a newer PSBar version ($installed) than this central host ($versionText). " +
                                                "Nothing was changed. Use -Force to go back to $versionText.")
            }
        }

        # --- 3. Confirmation, Location row, catalog and configuration (local) ------------------
        foreach ($hostName in (& $active)) {
            $entry = $state[$hostName]
            $from  = 'not installed'
            if ($entry.PreviousVersion) { $from = "now $($entry.PreviousVersion)" }
            if (-not $PSCmdlet.ShouldProcess($hostName, "Install PSBar $versionText ($from)")) {
                # Skipped: no result object for this host.
                $entry.Done = $true
                continue
            }

            try {
                $locationName = $locationNames[$hostName]
                $locationId = Register-PSBarLocation -HostName $hostName -LocationName $locationName -ErrorAction Stop
                Write-PSBarLog -Message "Install-PSBar ${hostName}: location '$locationName' ($locationId)." -Level Info

                $endpointConfig = Get-PSBarEndpointConfig -CentralConfig $centralConfig -LocationName $locationName -LocationId $locationId
                $plainConfig = @{}
                foreach ($key in $endpointConfig.Keys) { $plainConfig[$key] = $endpointConfig[$key] }
                $null = Test-PSBarConfig -Config $plainConfig -ErrorAction Stop

                $entry.ConfigText = ConvertTo-PSBarEndpointConfigText -Config $endpointConfig

                # Depth 5: a remoting argument is serialized only a few levels deep,
                # the products in the catalog would arrive as text.
                $catalog = Get-PSBarCatalog -LocationId $locationId -ErrorAction Stop
                $catalogFile = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath "psbar-catalog-$([guid]::NewGuid().ToString('N')).xml"
                $localCatalogFiles.Add($catalogFile)
                $catalog | Export-Clixml -Path $catalogFile -Depth 5 -ErrorAction Stop
                $entry.CatalogFile = $catalogFile
                Write-PSBarLog -Message "Install-PSBar ${hostName}: configuration and catalog ($(@($catalog.Products).Count) product(s)) prepared." -Level Info
            }
            catch {
                & $complete $hostName 'Failed' "Preparing the installation failed: $($_.Exception.Message)"
            }
        }

        # --- 4a. Sessions, opened in parallel ---------------------------------------------------
        $toConnect = & $active
        if ($toConnect.Count -gt 0) {
            # SilentlyContinue on purpose, as in the setup step below: a host
            # without a session must not stop the others.
            $sessionErrors = $null
            $opened = New-Object -TypeName 'System.Collections.Generic.List[object]'
            try {
                New-PSSession -ComputerName $toConnect -ThrottleLimit $ThrottleLimit @credentialParameter `
                              -ErrorAction SilentlyContinue -ErrorVariable sessionErrors |
                    ForEach-Object { $opened.Add($_) }
            }
            catch {
                $sessionErrors = @($sessionErrors) + @($_)
            }
            foreach ($session in $opened) {
                $match = @($toConnect | Where-Object { $_ -eq $session.ComputerName })
                if ($match.Count -gt 0) { $sessions[$match[0]] = $session }
            }
            foreach ($hostName in $toConnect) {
                if (-not $sessions.ContainsKey($hostName)) {
                    $reason = Get-PSBarRemoteErrorMessage -ErrorRecord @($sessionErrors) -HostName $hostName -HostCount $toConnect.Count
                    & $complete $hostName 'Failed' "Could not open a session: $reason"
                }
            }
        }

        # --- 4b. Copy, one host after the other ---------------------------------------------------
        # A copy that breaks off (for example when the host is short on memory
        # and its WinRM process stops) gets one new attempt. Every attempt
        # starts with a fresh staging folder, so it is safe to repeat; a broken
        # session is replaced by a new one first.
        $copyAttempts     = 2
        $copyRetrySeconds = 10
        foreach ($hostName in (& $active)) {
            $entry   = $state[$hostName]
            $staging = $null
            for ($attempt = 1; $attempt -le $copyAttempts; $attempt++) {
                $session = $sessions[$hostName]
                try {
                    # Paths on the host itself, and a fresh staging folder.
                    $target = Invoke-Command -Session $session -ErrorAction Stop -ScriptBlock {
                        $sqliteVersion = $using:sqliteVersion
                        $modules = Join-Path -Path $env:ProgramFiles -ChildPath 'WindowsPowerShell\Modules'
                        # A fixed folder, so the parallel step finds it without
                        # extra data per host. Leftovers of an earlier run go first.
                        $root    = Join-Path -Path $env:ProgramData -ChildPath 'PSBar\install'
                        if (Test-Path -Path $root) { Remove-Item -Path $root -Recurse -Force -ErrorAction Stop }
                        $null = New-Item -Path (Join-Path -Path $root -ChildPath 'PSBar') -ItemType Directory -Force -ErrorAction Stop
                        $null = New-Item -Path (Join-Path -Path $root -ChildPath 'PSSQLite') -ItemType Directory -Force -ErrorAction Stop
                        New-Object -TypeName PSObject -Property @{
                            Modules         = $modules
                            Staging         = $root
                            SqliteInstalled = (Test-Path -Path (Join-Path -Path $modules -ChildPath "PSSQLite\$sqliteVersion\PSSQLite.psd1") -PathType Leaf)
                        }
                    }
                    $staging = $target.Staging

                    if (-not $target.SqliteInstalled) {
                        Copy-PSBarItemToSession -Session $session -Path $sqliteItems -Destination (Join-Path -Path $staging -ChildPath 'PSSQLite') -Recurse -ErrorAction Stop
                        Write-PSBarLog -Message "Install-PSBar ${hostName}: copied PSSQLite $sqliteVersion." -Level Info
                    }
                    Copy-PSBarItemToSession -Session $session -Path $psbarItems -Destination (Join-Path -Path $staging -ChildPath 'PSBar') -Recurse -ErrorAction Stop
                    Copy-PSBarItemToSession -Session $session -Path $entry.CatalogFile -Destination (Join-Path -Path $staging -ChildPath 'catalog.xml') -ErrorAction Stop
                    Write-PSBarLog -Message "Install-PSBar ${hostName}: copied PSBar $versionText." -Level Info

                    # Move the copies into place. A same version (with -Force) is
                    # first renamed to .bak, and only removed when the move worked.
                    Invoke-Command -Session $session -ErrorAction Stop -ArgumentList $target.Modules, $staging, $sqliteVersion, $versionText, (-not $target.SqliteInstalled), $entry.ConfigText -ScriptBlock {
                        param ($modules, $staging, $sqliteVersion, $version, $installSqlite, $configText)
                        if ($installSqlite) {
                            $sqliteParent = Join-Path -Path $modules -ChildPath 'PSSQLite'
                            $null = New-Item -Path $sqliteParent -ItemType Directory -Force -ErrorAction Stop
                            Move-Item -Path (Join-Path -Path $staging -ChildPath 'PSSQLite') -Destination (Join-Path -Path $sqliteParent -ChildPath $sqliteVersion) -ErrorAction Stop
                        }

                        $psbarParent = Join-Path -Path $modules -ChildPath 'PSBar'
                        $psbarTarget = Join-Path -Path $psbarParent -ChildPath $version
                        $psbarBackup = "$psbarTarget.bak"
                        $null = New-Item -Path $psbarParent -ItemType Directory -Force -ErrorAction Stop
                        Remove-Item -Path (Join-Path -Path $staging -ChildPath 'PSBar\Data\demo') -Recurse -Force -ErrorAction SilentlyContinue
                        if (Test-Path -Path $psbarTarget) {
                            if (Test-Path -Path $psbarBackup) { Remove-Item -Path $psbarBackup -Recurse -Force -ErrorAction Stop }
                            Move-Item -Path $psbarTarget -Destination $psbarBackup -ErrorAction Stop
                        }
                        Move-Item -Path (Join-Path -Path $staging -ChildPath 'PSBar') -Destination $psbarTarget -ErrorAction Stop
                        if (Test-Path -Path $psbarBackup) { Remove-Item -Path $psbarBackup -Recurse -Force -ErrorAction SilentlyContinue }

                        # The configuration of this host, for the parallel step.
                        Set-Content -Path (Join-Path -Path $staging -ChildPath 'PSBar.config.psd1') -Value $configText -Encoding UTF8 -ErrorAction Stop
                    }
                    Write-PSBarLog -Message "Install-PSBar ${hostName}: PSBar $versionText is in $($target.Modules)\PSBar\$versionText." -Level Info
                    break
                }
                catch {
                    $copyError = $_.Exception.Message
                    if ($attempt -lt $copyAttempts) {
                        Write-PSBarLog -Message "Install-PSBar ${hostName}: copy attempt $attempt failed ($copyError); trying again in $copyRetrySeconds s." -Level Warning
                        Start-Sleep -Seconds $copyRetrySeconds
                        if (@('Broken', 'Closed') -contains [string]$session.State) {
                            try {
                                Remove-PSSession -Session $session -ErrorAction SilentlyContinue
                                $sessions[$hostName] = New-PSSession -ComputerName $hostName @credentialParameter -ErrorAction Stop
                                Write-PSBarLog -Message "Install-PSBar ${hostName}: opened a new session after a broken one." -Level Info
                            }
                            catch {
                                $sessions.Remove($hostName)
                                & $complete $hostName 'Failed' "Copying to $hostName failed: $copyError (a new session could not be opened: $($_.Exception.Message))"
                                break
                            }
                        }
                        continue
                    }
                    & $complete $hostName 'Failed' "Copying to $hostName failed after $copyAttempts attempts: $copyError"
                    if ($staging) {
                        Invoke-Command -Session $session -ErrorAction SilentlyContinue -ScriptBlock {
                            Remove-Item -Path $using:staging -Recurse -Force -ErrorAction SilentlyContinue
                        }
                    }
                }
            }
        }

        # --- 5 and 6. Configuration and setup on the hosts, in parallel -----------------------------
        $toSetUp = & $active
        if ($toSetUp.Count -gt 0) {
            $remoteSetup = {
                param ($version)
                $configFolder = Join-Path -Path $env:ProgramData -ChildPath 'PSBar'
                $configFile   = Join-Path -Path $configFolder -ChildPath 'PSBar.config.psd1'
                $staging      = Join-Path -Path $configFolder -ChildPath 'install'
                $step = 'configuration'
                try {
                    # 5. Configuration: read the new file back as a check, keep
                    # the old one as .bak, then replace it.
                    $newConfig = Join-Path -Path $staging -ChildPath 'PSBar.config.psd1'
                    $null = Import-PowerShellDataFile -Path $newConfig -ErrorAction Stop
                    if (Test-Path -Path $configFile) {
                        Copy-Item -Path $configFile -Destination "$configFile.bak" -Force -ErrorAction Stop
                    }
                    Copy-Item -Path $newConfig -Destination $configFile -Force -ErrorAction Stop

                    # 6. The new version, with this configuration.
                    $step = 'Import-Module'
                    $module = Import-Module -Name PSBar -RequiredVersion $version -Force -PassThru -ErrorAction Stop
                    $null = Get-PSBarConfig -Path $configFile -Force -ErrorAction Stop

                    # Register-PSBarEventSource is private: run it inside the module.
                    $step = 'Register-PSBarEventSource'
                    $null = & $module { Register-PSBarEventSource -ErrorAction Stop }

                    $step = 'Initialize-PSBarDatabase'
                    $database = Initialize-PSBarDatabase -ErrorAction Stop

                    $step = 'Import-PSBarCatalog'
                    $import = @(Import-Clixml -Path (Join-Path -Path $staging -ChildPath 'catalog.xml') -ErrorAction Stop |
                                Import-PSBarCatalog -ErrorAction Stop)
                    $summary = ($import | ForEach-Object { "$($_.Type) $($_.Inserted) new, $($_.Updated) updated" }) -join ', '

                    # The service account: remoting without administrator rights,
                    # and Modify on the data and log folders of this host.
                    $step   = 'Grant-PSBarServiceAccess'
                    $access = ''
                    $localConfig = Get-PSBarConfig -ErrorAction Stop
                    if (-not [string]::IsNullOrWhiteSpace([string]$localConfig.ServiceAccount)) {
                        $granted = @(& $module {
                                param ($account, $paths)
                                Grant-PSBarServiceAccess -Account $account -Path $paths -RemoteManagement -ErrorAction Stop
                            } $localConfig.ServiceAccount @($localConfig.DataPath, $localConfig.LogPath))
                        $added  = @($granted | Where-Object { $_.Change -eq 'Added' }).Count
                        $access = "Service account $($localConfig.ServiceAccount): $added right(s) added, $($granted.Count - $added) already in place."
                    }

                    # The role groups: a bar employee writes the local database
                    # under his own account (version 1.4.0).
                    $step = 'Grant-PSBarRoleAccess'
                    $roleRights = @(& $module {
                            param ($paths)
                            Grant-PSBarRoleAccess -Path $paths -ErrorAction Stop
                        } @($localConfig.DataPath, $localConfig.LogPath))
                    $roleAdded  = @($roleRights | Where-Object { $_.Change -eq 'Added' }).Count
                    $roleAccess = "Role groups: $roleAdded right(s) added, $($roleRights.Count - $roleAdded) already in place."

                    # The nightly maintenance of this host (backup, cleanup), as SYSTEM.
                    $step = 'Register-PSBarTask'
                    $task = Register-PSBarTask -Type Maintenance -Confirm:$false -ErrorAction Stop
                    $taskText = "Maintenance task $($task.Status.ToLowerInvariant()), daily at $($task.Time)."

                    # The shortcut to the dashboard (version 1.4.0): helpful, not
                    # needed for PSBar itself, so a problem does not fail the install.
                    $step = 'Set-PSBarStartMenuShortcut'
                    try {
                        $shortcut = & $module {
                            $definition = Get-PSBarShortcutDefinition -HostRole Endpoint
                            Set-PSBarStartMenuShortcut -Name $definition.Name -Arguments $definition.Arguments `
                                -Description $definition.Description -Confirm:$false -ErrorAction Stop
                        }
                        $shortcutText = "Start menu shortcut '$($shortcut.Name)' $($shortcut.Change.ToLowerInvariant())."
                    }
                    catch {
                        $shortcutText = "The start menu shortcut could not be made: $($_.Exception.Message)"
                    }

                    New-Object -TypeName PSObject -Property @{
                        Success       = $true
                        Step          = ''
                        Error         = ''
                        SchemaVersion = $database.SchemaVersion
                        Catalog       = $summary
                        ServiceAccess = $access
                        RoleAccess    = $roleAccess
                        Task          = $taskText
                        Shortcut      = $shortcutText
                    }
                }
                catch {
                    New-Object -TypeName PSObject -Property @{
                        Success       = $false
                        Step          = $step
                        Error         = $_.Exception.Message
                        SchemaVersion = $null
                        Catalog       = ''
                        ServiceAccess = ''
                        RoleAccess    = ''
                        Task          = ''
                        Shortcut      = ''
                    }
                }
                finally {
                    Remove-Item -Path $staging -Recurse -Force -ErrorAction SilentlyContinue
                }
            }

            # SilentlyContinue on purpose: with Stop, one host that fails would
            # stop the setup on all other hosts. Errors are matched per host.
            $setupErrors  = $null
            $setupResults = New-Object -TypeName 'System.Collections.Generic.List[object]'
            $setupSessions = @($toSetUp | ForEach-Object { $sessions[$_] })
            try {
                Invoke-Command -Session $setupSessions -ThrottleLimit $ThrottleLimit -ArgumentList $versionText -ScriptBlock $remoteSetup `
                               -ErrorAction SilentlyContinue -ErrorVariable setupErrors |
                    ForEach-Object { $setupResults.Add($_) }
            }
            catch {
                $setupErrors = @($setupErrors) + @($_)
            }

            foreach ($hostName in $toSetUp) {
                $entry  = $state[$hostName]
                $result = $setupResults | Where-Object { $_.PSComputerName -eq $sessions[$hostName].ComputerName } | Select-Object -First 1
                if ($null -eq $result) {
                    $reason = Get-PSBarRemoteErrorMessage -ErrorRecord @($setupErrors) -HostName $hostName -HostCount $toSetUp.Count
                    & $complete $hostName 'Failed' "The setup on the host did not finish: $reason"
                    continue
                }
                if (-not $result.Success) {
                    & $complete $hostName 'Failed' "PSBar $versionText was copied, but step '$($result.Step)' failed on the host: $($result.Error)"
                    continue
                }

                $previous = $entry.PreviousVersion -as [version]
                if ($null -eq $previous) {
                    $status = 'Installed'
                    $what   = "Installed PSBar $versionText"
                }
                elseif ($previous -eq $version) {
                    $status = 'Installed'
                    $what   = "Reinstalled PSBar $versionText (-Force)"
                }
                else {
                    $status = 'Upgraded'
                    $what   = "Changed PSBar from $previous to $versionText; $previous stays available"
                }
                $message = "$what. Schema version $($result.SchemaVersion). Catalog: $($result.Catalog)."
                if (-not [string]::IsNullOrEmpty([string]$result.ServiceAccess)) { $message += " $($result.ServiceAccess)" }
                if (-not [string]::IsNullOrEmpty([string]$result.RoleAccess)) { $message += " $($result.RoleAccess)" }
                if (-not [string]::IsNullOrEmpty([string]$result.Task)) { $message += " $($result.Task)" }
                if (-not [string]::IsNullOrEmpty([string]$result.Shortcut)) { $message += " $($result.Shortcut)" }
                & $complete $hostName $status $message
            }
        }
    }
    finally {
        # --- 7. Always close the sessions and remove the local temp files ---------------------------
        foreach ($session in $sessions.Values) {
            Remove-PSSession -Session $session -ErrorAction SilentlyContinue
        }
        foreach ($file in $localCatalogFiles) {
            Remove-Item -Path $file -Force -ErrorAction SilentlyContinue
        }
    }

    # --- Results ----------------------------------------------------------------------------------
    foreach ($hostName in $hosts) {
        $entry = $state[$hostName]
        if ($null -eq $entry.Status) { continue }
        [PSCustomObject]@{
            PSTypeName      = 'PSBar.InstallResult'
            HostName        = $hostName
            Status          = $entry.Status
            PreviousVersion = $entry.PreviousVersion
            Version         = $versionText
            DurationSeconds = [math]::Round($entry.Stopwatch.Elapsed.TotalSeconds, 1)
            Message         = $entry.Message
        }
    }
}
