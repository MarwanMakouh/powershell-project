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

    # Mail settings, for Send-PSBarOrderProposal. Credentials are never
    # stored here: an SMTP account is asked with Get-Credential.
    # Folder for exported order proposals (Export-PSBarOrderProposal without
    # -Path). Optional, default '%ProgramData%\PSBar\export'.
    ExportPath                = '%ProgramData%\PSBar\export'

    # Local time of the nightly run (Invoke-PSBarScheduledRun), HH:mm.
    # The maintenance task runs one hour later. Optional, default '02:30'.
    ScheduleTime              = '02:30'

    # Days on which the nightly run makes an order proposal and mails it with
    # the daily report. English day names; @() means never. Optional, default
    # @('Monday').
    ProposalDays              = @('Monday')

    # Days that database backups and log files are kept by the maintenance
    # task (Invoke-PSBarMaintenance). The newest three backups are always
    # kept. 1 to 365, optional, default 7.
    BackupRetentionDays       = 7

    # How fast the learned activity factors follow a new activity
    # (Update-PSBarActivityFactor): the weight of the newest measurement in
    # the exponential smoothing, greater than 0 and at most 1. 0.3 means 30
    # percent for the new activity, 70 percent for the history. Optional,
    # default 0.3.
    ActivityLearningRate      = 0.3

    # Where the central host gets its list of bar locations (version 1.2.0):
    # 'Config' takes Endpoints above; 'ADGroup' takes the computers in the AD
    # group EndpointGroup, with the description of each computer object as
    # LocationName (empty: the computer name). Optional, default 'Config'.
    EndpointSource            = 'Config'

    # The AD group of the bar locations, without the domain. Only used when
    # EndpointSource is 'ADGroup'. Optional, default 'PSBar-Endpoints'.
    EndpointGroup             = 'PSBar-Endpoints'

    # The domain account of the scheduled tasks, as DOMAIN\name. Optional.
    # Install-PSBar and Initialize-PSBarCentral give it Modify rights on the
    # data, log (and export) folders, and on the bar locations membership of
    # Remote Management Users. It never becomes an administrator; its PSBar
    # role comes from its AD group (PSBar-Managers in the lab).
    ServiceAccount            = 'BAR\svc-psbar'

    Mail                      = @{
        # 'Smtp' sends through the SMTP server. 'PickupDirectory' only writes
        # every mail as an .eml file in PickupDirectory, without sending: for
        # tests and demos without a mail server. Optional, default 'Smtp'.
        DeliveryMethod  = 'Smtp'

        # Name or address of the SMTP server (needed for 'Smtp').
        SmtpServer      = 'smtp.bar.lab'

        # SMTP port (25 without TLS, 587 with STARTTLS). Needed for 'Smtp'.
        Port            = 25

        # Encrypt the connection with TLS (STARTTLS). Optional, default $false.
        UseSsl          = $false

        # Sender address of PSBar mails.
        From            = 'psbar@bar.lab'

        # Address of the person responsible for orders: Send-PSBarOrderProposal
        # sends the proposal here by default.
        To              = 'bestellingen@bar.lab'

        # SMTP server with authentication: the name of a credential stored
        # with Save-PSBarCredential, as the account that sends (svc-psbar).
        # Optional; without it the mail is sent without logging on.
        # CredentialName  = 'smtp'

        # Folder for the .eml files (needed for 'PickupDirectory').
        PickupDirectory = '%ProgramData%\PSBar\mail'
    }
}
