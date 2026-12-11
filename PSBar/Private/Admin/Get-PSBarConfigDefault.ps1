function Get-PSBarConfigDefault {
    <#
    .SYNOPSIS
        Returns the optional configuration keys with their default values.

    .DESCRIPTION
        Optional keys may be left out of PSBar.config.psd1. Get-PSBarConfig
        then fills in the default from here, so configuration files written
        before a key existed (for example on hosts that are installed
        already) stay valid.

        One place for the defaults: Get-PSBarConfig, Test-PSBarConfig and
        Initialize-PSBarCentral all read them from this function.

          SyncBatchSize   500  maximum number of stock counts and deliveries
                               pulled per endpoint in one sync run
          StaleSyncHours  26   hours without a successful sync after which
                               an endpoint gets a warning
          ExportPath      '%ProgramData%\PSBar\export'
                               folder for exported order proposals
                               (Export-PSBarOrderProposal without -Path)
          ScheduleTime    '02:30'
                               local time of the nightly run
                               (Invoke-PSBarScheduledRun)
          ProposalDays    @('Monday')
                               days on which the nightly run makes and mails
                               an order proposal
          BackupRetentionDays  7
                               days that database backups and log files are
                               kept (Invoke-PSBarMaintenance); the newest
                               three backups are always kept
          ActivityLearningRate  0.3
                               alpha of the exponential smoothing of the
                               activity factors (Update-PSBarActivityFactor):
                               the weight of a new measurement
          EndpointSource  'Config'
                               where the list of bar locations comes from:
                               'Config' (Endpoints in this file) or
                               'ADGroup' (the computers in EndpointGroup)
          EndpointGroup   'PSBar-Endpoints'
                               the AD group of the bar locations, used when
                               EndpointSource is 'ADGroup'

        ServiceAccount is optional too, but has no default: without it no
        rights are set for a service account.

        Returns a new hashtable on every call, so a caller can change it
        without changing the defaults.

    .EXAMPLE
        $defaults = Get-PSBarConfigDefault
        $defaults.SyncBatchSize

        Returns 500.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param ()

    @{
        SyncBatchSize  = 500
        StaleSyncHours = 26
        ExportPath     = '%ProgramData%\PSBar\export'
        ScheduleTime   = '02:30'
        ProposalDays   = @('Monday')
        BackupRetentionDays = 7
        ActivityLearningRate = 0.3
        EndpointSource = 'Config'
        EndpointGroup  = 'PSBar-Endpoints'
    }
}
