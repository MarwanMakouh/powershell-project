# PSBar configuration - example
#
# Copy this file, rename it to PSBar.config.psd1 and adjust the values.
# Get-PSBarConfig looks for the file in this order:
#   1. the path given with Get-PSBarConfig -Path
#   2. the path in the environment variable PSBAR_CONFIG
#   3. %ProgramData%\PSBar\PSBar.config.psd1 (C:\ProgramData\PSBar\...)
# The real Config\PSBar.config.psd1 is never committed (see .gitignore).
#
# This is a PowerShell data file: only literal values are allowed, no
# variables or commands. In DataPath and LogPath environment variables can be
# written as %NAME%; they are expanded when the file is loaded.
#
# Never put passwords in this file.
@{
    # Role of this machine: 'Central' for PSBAR-CENTRAL, 'Endpoint' for a bar
    # location (PSBAR-CAFE, PSBAR-AFD1).
    HostRole                  = 'Central'

    # Name of this bar location. Required when HostRole is 'Endpoint', for
    # example 'Cafetaria' on PSBAR-CAFE. Empty on the central host.
    # On an endpoint, also fill in LocationId below.
    LocationName              = ''

    # Unique ID (GUID) of this bar location, the same as its Id in the
    # Location table. Required when HostRole is 'Endpoint'; filled in by
    # Install-PSBar. Empty on the central host.
    LocationId                = ''

    # Folder for the SQLite database(s) of this machine.
    DataPath                  = '%ProgramData%\PSBar\data'

    # Folder for the PSBar log files.
    LogPath                   = '%ProgramData%\PSBar\logs'

    # Minimum level that is logged: 'Debug', 'Info', 'Warning' or 'Error'.
    LogLevel                  = 'Info'

    # Source name used for entries in the Windows Application event log.
    EventLogSource            = 'PSBar'

    # Maximum number of endpoints the central host contacts at the same time
    # (passed to Invoke-Command -ThrottleLimit).
    ThrottleLimit             = 5

    # Maximum allowed clock difference, in seconds, between the central host
    # and an endpoint before the status check reports a problem. Synchronization
    # relies on UTC timestamps, and Kerberos fails above 5 minutes.
    ClockSkewThresholdSeconds = 120

    # Maximum number of stock counts and deliveries the central host pulls
    # from one endpoint in one sync run (1-10000). What is left comes in the
    # next run. Optional; default 500.
    SyncBatchSize             = 500

    # Hours without a successful sync after which an endpoint gets a warning
    # in the status check (1-8760). 26 = a daily sync plus two hours of
    # margin. Optional; default 26.
    StaleSyncHours            = 26

    # Product categories that can be used in the catalog. Every product
    # belongs to exactly one of these categories.
    Categories                = @('Bier', 'Wijn', 'Frisdrank', 'Water', 'Chips', 'Chocolade')

    # The endpoints the central host manages. Each entry needs HostName (the
    # computer name) and LocationName (the bar location on that computer).
    # Only used on the central host; may be @() on an endpoint.
    Endpoints                 = @(
        @{ HostName = 'PSBAR-CAFE'; LocationName = 'Cafetaria' },
        @{ HostName = 'PSBAR-AFD1'; LocationName = 'Afdelingsbar' }
    )

    # PSBar roles and the AD groups that grant them. A user who is a member of
    # one of the groups of a role gets that role.
    Roles                     = @{
        Teller  = @('BAR\PSBar-Tellers')
        Manager = @('BAR\PSBar-Managers')
        Admin   = @('BAR\PSBar-Admins')
    }

    # Mail settings for notifications. Placeholders for now; credentials are
    # never stored here.
    Mail                      = @{
        # Name or address of the SMTP server.
        SmtpServer = 'smtp.bar.lab'

        # SMTP port (25 without TLS, 587 with STARTTLS).
        Port       = 25

        # Sender address of PSBar notifications.
        From       = 'psbar@bar.lab'
    }
}
