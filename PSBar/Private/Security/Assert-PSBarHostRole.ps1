function Assert-PSBarHostRole {
    <#
    .SYNOPSIS
        Stops the calling action when it runs on the wrong kind of host.

    .DESCRIPTION
        Some actions only make sense on one kind of host: the catalog is
        managed on the central host, a stock count is entered on an endpoint.
        This function compares HostRole in the configuration with the role
        the action needs, and throws a terminating error when they differ.

        The optional -Reason explains why, so the message tells the user
        what to do, for example:
          "The catalog is managed centrally. This action must run on the
           central host (HostRole 'Central'), but this host is 'Endpoint'."

    .PARAMETER HostRole
        The host role the action needs: Central or Endpoint.

    .PARAMETER Reason
        Optional sentence that explains why the action needs that host.

    .EXAMPLE
        Assert-PSBarHostRole -HostRole Central -Reason 'The catalog is managed centrally.'

        Continues on the central host, throws an error on an endpoint.
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateSet('Central', 'Endpoint')]
        [string]$HostRole,

        [ValidateNotNullOrEmpty()]
        [string]$Reason
    )

    $config = Get-PSBarConfig -ErrorAction Stop
    if ($config.HostRole -eq $HostRole) {
        return
    }

    if ($HostRole -eq 'Central') {
        $where = 'the central host'
    }
    else {
        $where = 'an endpoint (bar location)'
    }

    $message = "This action must run on $where (HostRole '$HostRole'), but this host is '$($config.HostRole)'."
    if ($PSBoundParameters.ContainsKey('Reason')) {
        $message = "$Reason $message"
    }

    $exception   = New-Object -TypeName System.InvalidOperationException -ArgumentList $message
    $errorRecord = New-Object -TypeName System.Management.Automation.ErrorRecord -ArgumentList @(
        $exception, 'PSBarWrongHostRole', [System.Management.Automation.ErrorCategory]::InvalidOperation, $config.HostRole
    )
    throw $errorRecord
}
