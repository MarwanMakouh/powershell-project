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
    }
}
