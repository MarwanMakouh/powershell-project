function Initialize-PSBarCentral {
    <#
    .SYNOPSIS
        Sets up the central PSBar host in one go.

    .DESCRIPTION
        Prepares this computer as the central PSBar host, so no manual steps
        are needed. Run it as administrator on the central host
        (PSBAR-CENTRAL in the lab). It:

          1. checks that it runs as administrator and that PSSQLite is
             available, before anything is changed
          2. writes the configuration file
             $env:ProgramData\PSBar\PSBar.config.psd1 with HostRole 'Central',
             the endpoints and the AD groups of the roles, after validating it
             with Test-PSBarConfig
          3. registers the event log source of PSBar
          4. creates the central database, or brings its schema up to date,
             with Initialize-PSBarDatabase
          5. optionally loads suppliers and products from CSV files, through
             New-PSBarSupplier and New-PSBarProduct on the pipeline
          6. when the configuration has a ServiceAccount: gives that account
             Modify rights on the data, log and export folders, and on
             $env:ProgramData\PSBar\runs where the nightly run writes its
             result (Grant-PSBarServiceAccess). It does not become an
             administrator
          7. makes the secrets folder for Save-PSBarCredential and limits it
             to SYSTEM, Administrators and the ServiceAccount. The AD groups
             of the roles get Modify on the data, log and export folders
             (Grant-PSBarRoleAccess, version 1.4.0): a manager changes the
             catalog and exports proposals under his own account
          8. with -InstallModule: installs this PSBar module for all users in
             $env:ProgramFiles\WindowsPowerShell\Modules\PSBar\<version>
             (Copy-PSBarModule), so the scheduled tasks do not depend on the
             folder you work in
          9. the shortcut 'PSBar Beheer' to the dashboard in the start menu
             of all users (version 1.4.0, Set-PSBarStartMenuShortcut). It
             starts PSBar by name, so it needs the module for all users
             (-InstallModule). A shortcut that cannot be made gives a
             warning, not an error

        Running it again is safe:
          - an existing configuration file that is identical to the new one is
            left alone ('Unchanged'); a missing optional key such as
            SyncBatchSize counts as its default value, so an older file
            without it stays 'Unchanged'
          - an existing configuration file that differs stops the cmdlet,
            unless -Force is given; with -Force it is replaced and the old file
            is kept as PSBar.config.psd1.bak
          - an event source that already exists is not registered again
          - an existing database only gets the missing migrations
          - suppliers and products whose name already exists in the database
            are skipped
          - rights the service account has already are not set again

        Loading the CSV files needs the Manager role (an AD group in -ManagerGroup
        or -AdminGroup), on top of the administrator rights this cmdlet needs.
        Without that role the import is skipped with a warning, and the rest of
        the setup still runs. Then either:
          - add your account to one of those groups and run the cmdlet again in
            a new session (group membership is read at logon), or
          - let a manager load the files with Import-Csv and New-PSBarSupplier /
            New-PSBarProduct. That manager needs no administrator rights, but
            does need write access to the database file and its folder.

        The Mail settings get the placeholders of the example configuration;
        change them in the configuration file when mail is used.

        Supports -WhatIf and -Confirm.

    .PARAMETER Endpoints
        The bar locations this central host manages. One hashtable per
        location, with the keys HostName and LocationName, for example
        @{ HostName = 'PSBAR-CAFE'; LocationName = 'Cafetaria' }.

    .PARAMETER TellerGroup
        AD group(s) that grant the Teller role. Default: BAR\PSBar-Tellers.

    .PARAMETER ManagerGroup
        AD group(s) that grant the Manager role. Default: BAR\PSBar-Managers.

    .PARAMETER AdminGroup
        AD group(s) that grant the Admin role. Default: BAR\PSBar-Admins.

    .PARAMETER DataPath
        Folder for the database. %NAME% environment variables are allowed and
        are stored as written, so the file stays valid on another computer.
        Default: '%ProgramData%\PSBar\data'.

    .PARAMETER LogPath
        Folder for the log files. %NAME% environment variables are allowed.
        Default: '%ProgramData%\PSBar\logs'.

    .PARAMETER ServiceAccount
        The domain account of the scheduled tasks, as DOMAIN\name, for
        example 'BAR\svc-psbar'. Stored as ServiceAccount in the
        configuration; Install-PSBar copies it to the bar locations. Without
        it, no rights are set for a service account.

    .PARAMETER SupplierCsv
        CSV file with suppliers, columns Name, Email, LeadTimeDays and
        ReviewDays. Example: PSBar\Data\demo\suppliers.csv.

    .PARAMETER ProductCsv
        CSV file with products, columns Name, Category, Supplier, PackSize and
        MinStock. Suppliers are loaded first, so a product may refer to a
        supplier from -SupplierCsv. Example: PSBar\Data\demo\products.csv.

    .PARAMETER InstallModule
        Also install this PSBar module for all users, in
        $env:ProgramFiles\WindowsPowerShell\Modules\PSBar\<version>. Needed
        before Register-PSBarTask. Running it again only copies when a file
        changed.

    .PARAMETER Force
        Replace an existing configuration file that differs from the new one.
        The old file is kept as PSBar.config.psd1.bak.

    .EXAMPLE
        $endpoints = @(
            @{ HostName = 'PSBAR-CAFE'; LocationName = 'Cafetaria' }
            @{ HostName = 'PSBAR-AFD1'; LocationName = 'Afdelingsbar' }
        )
        Initialize-PSBarCentral -Endpoints $endpoints -WhatIf

        Shows what would be set up, without changing anything.

    .EXAMPLE
        $demo = Join-Path -Path (Split-Path -Path (Get-Module PSBar).Path) -ChildPath 'Data\demo'
        Initialize-PSBarCentral -Endpoints $endpoints `
            -SupplierCsv (Join-Path $demo 'suppliers.csv') -ProductCsv (Join-Path $demo 'products.csv')

        Sets up the central host and loads the demo catalog.

    .EXAMPLE
        Initialize-PSBarCentral -Endpoints $endpoints -ManagerGroup 'BAR\PSBar-Managers', 'BAR\Bar-Leiding' -Force

        Replaces an existing configuration, with two groups for the Manager role.

    .EXAMPLE
        Initialize-PSBarCentral -Endpoints $endpoints -ServiceAccount 'BAR\svc-psbar' -Force

        Adds the service account to the configuration and gives it Modify
        rights on the data, log and export folders.

    .NOTES
        Role:     Administrator rights; the Manager role only for loading
                  the CSV files.
        Runs on:  The central host.
        Changes:  The configuration file, the event log source, the
                  database, folder permissions, the start menu shortcut
                  'PSBar Beheer' and, with -InstallModule, the installed
                  module.

        -Force replaces the configuration with the values of the
        parameters: settings changed by hand, such as Mail, go back to the
        placeholders. The old file is kept as PSBar.config.psd1.bak, so
        copy those settings back from there. Without -Force a file that
        differs stops the cmdlet, so it is never overwritten by accident.

    .LINK
        about_PSBar
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType('PSBar.CentralSetupResult')]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateScript({
                foreach ($field in @('HostName', 'LocationName')) {
                    if (-not ($_[$field] -is [string]) -or [string]::IsNullOrWhiteSpace($_[$field])) {
                        throw "Every endpoint needs a $field, for example @{ HostName = 'PSBAR-CAFE'; LocationName = 'Cafetaria' }."
                    }
                }
                $true
            })]
        [hashtable[]]$Endpoints,

        [ValidateNotNullOrEmpty()]
        [string[]]$TellerGroup = @('BAR\PSBar-Tellers'),

        [ValidateNotNullOrEmpty()]
        [string[]]$ManagerGroup = @('BAR\PSBar-Managers'),

        [ValidateNotNullOrEmpty()]
        [string[]]$AdminGroup = @('BAR\PSBar-Admins'),

        [ValidateNotNullOrEmpty()]
        [string]$DataPath = '%ProgramData%\PSBar\data',

        [ValidateNotNullOrEmpty()]
        [string]$LogPath = '%ProgramData%\PSBar\logs',

        [ValidatePattern('^[^\\\s][^\\]*\\[^\\\s]([^\\]*[^\\\s])?$')]
        [string]$ServiceAccount,

        [ValidateScript({
                if (-not (Test-Path -Path $_ -PathType Leaf)) { throw "CSV file not found: '$_'." }
                $true
            })]
        [string]$SupplierCsv,

        [ValidateScript({
                if (-not (Test-Path -Path $_ -PathType Leaf)) { throw "CSV file not found: '$_'." }
                $true
            })]
        [string]$ProductCsv,

        [switch]$InstallModule,

        [switch]$Force
    )

    # --- Checks before anything is changed ---------------------------------------------
    if (-not (Test-PSBarAdministrator)) {
        throw 'Initialize-PSBarCentral must be run as administrator. Start PowerShell with "Run as administrator".'
    }
    # The database is the heart of the central host: without PSSQLite, stop now
    # instead of leaving a configuration without a database behind.
    Assert-PSBarSqliteAvailable

    $configFolder = Join-Path -Path $env:ProgramData -ChildPath 'PSBar'
    $configFile   = Join-Path -Path $configFolder -ChildPath 'PSBar.config.psd1'

    if ((-not [string]::IsNullOrEmpty($env:PSBAR_CONFIG)) -and ($env:PSBAR_CONFIG -ne $configFile)) {
        Write-Warning ("PSBAR_CONFIG points to '$env:PSBAR_CONFIG', so other PSBar commands will not use " +
                       "'$configFile'. Remove that environment variable to use the configuration written here.")
    }

    # --- Build the new configuration ---------------------------------------------------
    # Only HostName and LocationName are copied: other keys in the given
    # hashtables are not part of the configuration.
    $endpointList = @(foreach ($endpoint in $Endpoints) {
            @{ HostName = $endpoint['HostName'].Trim(); LocationName = $endpoint['LocationName'].Trim() }
        })

    # Fixed key order, the same as in the example file and in Set-PSBarConfig.
    $defaults = Get-PSBarConfigDefault
    $ordered = [ordered]@{
        HostRole                  = 'Central'
        LocationName              = ''
        LocationId                = ''
        DataPath                  = $DataPath
        LogPath                   = $LogPath
        LogLevel                  = 'Info'
        EventLogSource            = 'PSBar'
        ThrottleLimit             = 5
        ClockSkewThresholdSeconds = 120
        SyncBatchSize             = $defaults.SyncBatchSize
        StaleSyncHours            = $defaults.StaleSyncHours
        Categories                = @('Bier', 'Wijn', 'Frisdrank', 'Water', 'Chips', 'Chocolade')
        Endpoints                 = $endpointList
        Roles                     = @{
            Teller  = @($TellerGroup)
            Manager = @($ManagerGroup)
            Admin   = @($AdminGroup)
        }
        ExportPath                = $defaults.ExportPath
        ScheduleTime              = $defaults.ScheduleTime
        ProposalDays              = $defaults.ProposalDays
        BackupRetentionDays       = $defaults.BackupRetentionDays
        ActivityLearningRate      = $defaults.ActivityLearningRate
        EndpointSource            = $defaults.EndpointSource
        EndpointGroup             = $defaults.EndpointGroup
        Mail                      = @{
            SmtpServer = 'smtp.bar.lab'
            Port       = 25
            From       = 'psbar@bar.lab'
        }
    }
    if ($PSBoundParameters.ContainsKey('ServiceAccount')) {
        $ordered.Insert($ordered.Count - 1, 'ServiceAccount', $ServiceAccount)
    }
    # Test-PSBarConfig expects a plain hashtable, like Import-PowerShellDataFile returns.
    $config = @{}
    foreach ($key in $ordered.Keys) { $config[$key] = $ordered[$key] }

    try {
        $null = Test-PSBarConfig -Config $config -ErrorAction Stop
    }
    catch {
        throw "The configuration for the central host is invalid, nothing was changed. $($_.Exception.Message)"
    }
    $newText = ConvertTo-PSBarPsd1 -InputObject $ordered

    # --- Compare with an existing configuration ----------------------------------------
    $configExists = Test-Path -Path $configFile -PathType Leaf
    $configAction = 'Created'
    if ($configExists) {
        try {
            $existing = Import-PowerShellDataFile -Path $configFile -ErrorAction Stop
            # A file written before an optional key existed means its default:
            # compare it as if the default were written in it.
            foreach ($key in $defaults.Keys) {
                if (-not $existing.ContainsKey($key)) { $existing[$key] = $defaults[$key] }
            }
            # Same key order as the new configuration, so the texts can be compared.
            $existingOrdered = [ordered]@{}
            foreach ($key in $ordered.Keys) {
                if ($existing.ContainsKey($key)) { $existingOrdered[$key] = $existing[$key] }
            }
            foreach ($key in ($existing.Keys | Sort-Object)) {
                if (-not $existingOrdered.Contains($key)) { $existingOrdered[$key] = $existing[$key] }
            }
            $existingText = ConvertTo-PSBarPsd1 -InputObject $existingOrdered
        }
        catch {
            # An unreadable file always counts as different.
            $existingText = $null
            Write-Verbose "Could not read the existing configuration '$configFile': $($_.Exception.Message)"
        }

        if ($existingText -ceq $newText) {
            $configAction = 'Unchanged'
            Write-Verbose "The configuration in '$configFile' is already correct."
        }
        elseif (-not $Force) {
            throw ("A different PSBar configuration already exists in '$configFile'. Nothing was changed. " +
                   'Use -Force to replace it (the old file is kept as .bak), or change it with Set-PSBarConfig.')
        }
        else {
            $configAction = 'Replaced'
        }
    }

    # --- Write the configuration ---------------------------------------------------------
    if ($configAction -ne 'Unchanged') {
        $verb = 'Create'
        if ($configAction -eq 'Replaced') { $verb = 'Replace' }
        if (-not $PSCmdlet.ShouldProcess($configFile, "$verb PSBar configuration (HostRole Central, $($endpointList.Count) endpoint(s))")) {
            # Without a configuration the next steps cannot run; only show them.
            $null = $PSCmdlet.ShouldProcess('Application event log', "Register event source 'PSBar'")
            $null = $PSCmdlet.ShouldProcess("psbar.db in $DataPath", 'Create PSBar database')
            if ($PSBoundParameters.ContainsKey('SupplierCsv')) {
                $null = $PSCmdlet.ShouldProcess($SupplierCsv, 'Load suppliers')
            }
            if ($PSBoundParameters.ContainsKey('ProductCsv')) {
                $null = $PSCmdlet.ShouldProcess($ProductCsv, 'Load products')
            }
            return
        }

        $newLine = [Environment]::NewLine
        $header = @(
            '# PSBar configuration of the central host'
            "# Written by Initialize-PSBarCentral on $([DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ'))."
            '# Comments are not kept when this file is written. See'
            '# Config\PSBar.config.example.psd1 for an explanation of every key.'
            '# Never put passwords in this file.'
        ) -join $newLine
        $content = $header + $newLine + $newText + $newLine

        # Temp file, read back, backup, replace: the same steps as Set-PSBarConfig.
        # -Confirm:$false: the user already confirmed once via ShouldProcess.
        $tempFile   = "$configFile.tmp"
        $backupFile = "$configFile.bak"
        try {
            if (-not (Test-Path -Path $configFolder -PathType Container)) {
                $null = New-Item -Path $configFolder -ItemType Directory -Force -Confirm:$false -ErrorAction Stop
            }
            Set-Content -Path $tempFile -Value $content -Encoding UTF8 -Confirm:$false -ErrorAction Stop

            $written = Import-PowerShellDataFile -Path $tempFile -ErrorAction Stop
            $null = Test-PSBarConfig -Config $written -ErrorAction Stop

            if ($configExists) {
                Copy-Item -Path $configFile -Destination $backupFile -Force -Confirm:$false -ErrorAction Stop
            }
            Move-Item -Path $tempFile -Destination $configFile -Force -Confirm:$false -ErrorAction Stop
        }
        catch {
            Remove-Item -Path $tempFile -Force -Confirm:$false -ErrorAction SilentlyContinue
            throw "Could not write the PSBar configuration '$configFile', the file was not changed: $($_.Exception.Message)"
        }
        Write-Verbose "$configAction $configFile."
    }

    # Load it explicitly by path, so the next steps use this configuration even
    # when PSBAR_CONFIG points elsewhere.
    try {
        $loaded = Get-PSBarConfig -Path $configFile -Force -ErrorAction Stop
    }
    catch {
        throw "The configuration '$configFile' could not be loaded: $($_.Exception.Message)"
    }
    if ($configAction -ne 'Unchanged') {
        Write-PSBarLog -Message "$configAction central configuration '$configFile' with $($endpointList.Count) endpoint(s)." -Level Info
    }

    # --- Event log source ---------------------------------------------------------------
    try {
        $eventSource = Register-PSBarEventSource -Source $loaded.EventLogSource -ErrorAction Stop
    }
    catch {
        throw "Registering the event log source '$($loaded.EventLogSource)' failed: $($_.Exception.Message)"
    }

    # --- Database -----------------------------------------------------------------------
    try {
        $database = Initialize-PSBarDatabase -ErrorAction Stop
    }
    catch {
        throw "Initializing the central database failed: $($_.Exception.Message)"
    }
    if ($null -eq $database) {
        # Only under -WhatIf for a database that does not exist yet: nothing to
        # load into and nothing to count.
        return
    }

    # --- Rights of the service account ----------------------------------------------------
    # The paths of the loaded configuration, with %NAME% already expanded.
    $serviceAccess = @()
    if (-not [string]::IsNullOrWhiteSpace([string]$loaded.ServiceAccount)) {
        try {
            $runsPath = Join-Path -Path $env:ProgramData -ChildPath 'PSBar\runs'
            $serviceAccess = @(Grant-PSBarServiceAccess -Account $loaded.ServiceAccount -ErrorAction Stop `
                                   -Path @($loaded.DataPath, $loaded.LogPath, $loaded.ExportPath, $runsPath))
        }
        catch {
            throw "Giving the service account $($loaded.ServiceAccount) its rights failed: $($_.Exception.Message)"
        }
    }

    # --- The role groups: they change the central database under their own account ---------
    try {
        $null = @(Grant-PSBarRoleAccess -Path @($loaded.DataPath, $loaded.LogPath, $loaded.ExportPath) -ErrorAction Stop)
    }
    catch {
        throw "Giving the role groups their rights failed: $($_.Exception.Message)"
    }

    # --- Secrets folder: only SYSTEM, Administrators and the service account --------------
    $secretFolder = Get-PSBarSecretPath
    try {
        if (-not (Test-Path -LiteralPath $secretFolder -PathType Container)) {
            if ($PSCmdlet.ShouldProcess($secretFolder, 'Create the secrets folder')) {
                $null = New-Item -Path $secretFolder -ItemType Directory -Force -Confirm:$false -ErrorAction Stop
            }
        }
        if (Test-Path -LiteralPath $secretFolder -PathType Container) {
            $null = Set-PSBarSecretFolderPermission -Path $secretFolder -ServiceAccount ([string]$loaded.ServiceAccount) -ErrorAction Stop
        }
    }
    catch {
        throw "Securing the secrets folder $secretFolder failed: $($_.Exception.Message)"
    }

    # --- The module for all users, for the scheduled tasks ------------------------------
    $moduleInstall = $null
    if ($InstallModule) {
        try {
            $moduleInstall = Copy-PSBarModule -ErrorAction Stop
        }
        catch {
            throw "Installing the module for all users failed: $($_.Exception.Message)"
        }
    }

    # --- The shortcut to the dashboard (version 1.4.0) -------------------------------------
    # Helpful, not needed for PSBar itself: a problem is a warning.
    $shortcut = $null
    try {
        $definition = Get-PSBarShortcutDefinition -HostRole Central
        $shortcut = Set-PSBarStartMenuShortcut -Name $definition.Name -Arguments $definition.Arguments -Description $definition.Description -ErrorAction Stop
    }
    catch {
        Write-Warning "The start menu shortcut to the dashboard could not be made: $($_.Exception.Message)"
    }

    # --- Suppliers and products from CSV --------------------------------------------------
    $suppliersAdded = 0
    $productsAdded  = 0
    $wantsImport = $PSBoundParameters.ContainsKey('SupplierCsv') -or $PSBoundParameters.ContainsKey('ProductCsv')

    if ($wantsImport -and -not (Test-PSBarPermission -Role Manager)) {
        # Initialize-PSBarCentral also needs administrator rights, which a
        # manager usually does not have. So name both ways to finish the job.
        # The cmdlets themselves need no administrator rights, only the Manager
        # role and write access to the database.
        $loadCommands = @()
        if ($PSBoundParameters.ContainsKey('SupplierCsv')) {
            $loadCommands += "Import-Csv -Path '$SupplierCsv' | New-PSBarSupplier"
        }
        if ($PSBoundParameters.ContainsKey('ProductCsv')) {
            $loadCommands += "Import-Csv -Path '$ProductCsv' | New-PSBarProduct"
        }
        Write-Warning ('The suppliers and products were not loaded: that needs the Manager role ' +
                       "(a member of $(@($ManagerGroup) + @($AdminGroup) -join ' or ')). The rest of the setup is done. " +
                       'Either add your account to one of those groups and run Initialize-PSBarCentral again in a ' +
                       'new PowerShell session, or let a manager with write access to the database load them: ' +
                       ($loadCommands -join '; ') + '.')
    }
    elseif ($wantsImport) {
        if ($PSBoundParameters.ContainsKey('SupplierCsv')) {
            $suppliersAdded = Import-PSBarCentralCsv -Path $SupplierCsv -Kind 'Supplier' -RequiredColumns @('Name')
        }
        if ($PSBoundParameters.ContainsKey('ProductCsv')) {
            $productsAdded = Import-PSBarCentralCsv -Path $ProductCsv -Kind 'Product' -RequiredColumns @('Name', 'Category')
        }
    }

    # --- Summary --------------------------------------------------------------------------
    $supplierCount = [int](Invoke-PSBarQuery -Query 'SELECT COUNT(*) FROM Supplier;' -As Scalar -ErrorAction Stop)
    $productCount  = [int](Invoke-PSBarQuery -Query 'SELECT COUNT(*) FROM Product;' -As Scalar -ErrorAction Stop)

    Write-PSBarLog -Message ("Central host ready: configuration $($configAction.ToLower()), schema version " +
                             "$($database.SchemaVersion), $suppliersAdded supplier(s) and $productsAdded product(s) added.") -Level Info

    [PSCustomObject]@{
        PSTypeName     = 'PSBar.CentralSetupResult'
        ConfigPath     = $configFile
        Configuration  = $configAction
        EventLogSource = $eventSource.Source
        DatabasePath   = $database.Path
        SchemaVersion  = $database.SchemaVersion
        Suppliers      = $supplierCount
        Products       = $productCount
        SuppliersAdded = $suppliersAdded
        ProductsAdded  = $productsAdded
        ServiceAccount = $loaded.ServiceAccount
        ServiceAccess  = $serviceAccess
        ModuleInstall  = $moduleInstall
        Shortcut       = $shortcut
    }
}
