function Assert-PSBarPermission {
    <#
    .SYNOPSIS
        Stops the calling action when the current user lacks a PSBar role.

    .DESCRIPTION
        Calls Test-PSBarPermission. When the role is present, nothing happens.
        When it is missing:
          - the refused attempt is logged as Warning (log file and event log),
            with the user and the action that was refused
          - a terminating error is thrown that says which role is needed and
            which groups grant it

        The warning is only logged, not shown as a separate warning on screen:
        the error already tells the user what is wrong.

        Use it as the first line of every public function that needs a role:
          Assert-PSBarPermission -Role Manager

    .PARAMETER Role
        The role the action needs: Teller, Manager or Admin.

    .EXAMPLE
        Assert-PSBarPermission -Role Admin

        Continues for a member of an Admin group, throws an error for anyone
        else.
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateSet('Teller', 'Manager', 'Admin')]
        [string]$Role
    )

    if (Test-PSBarPermission -Role $Role) {
        return
    }

    # Frame 0 is this function, frame 1 is the action that asked for the role.
    $callers = @(Get-PSCallStack)
    $action  = 'this action'
    if ($callers.Count -gt 1) {
        $callerName = $callers[1].Command -replace '<[^>]*>$', ''
        if (-not [string]::IsNullOrWhiteSpace($callerName)) {
            $action = $callerName
        }
    }

    $user           = '{0}\{1}' -f [Environment]::UserDomainName, [Environment]::UserName
    $grantingGroups = @(Get-PSBarRoleGroup -Role $Role)

    Write-PSBarLog -Message "Access denied: $user tried $action, which needs the role '$Role'." -Level Warning -WarningAction SilentlyContinue

    $message = "Access denied: $action needs the PSBar role '$Role'. " +
               "The groups that grant it are: $($grantingGroups -join ', '). " +
               "User '$user' is not a member of any of them."
    $exception   = New-Object -TypeName System.UnauthorizedAccessException -ArgumentList $message
    $errorRecord = New-Object -TypeName System.Management.Automation.ErrorRecord -ArgumentList @(
        $exception, 'PSBarPermissionDenied', [System.Management.Automation.ErrorCategory]::PermissionDenied, $Role
    )
    # throw (not ThrowTerminatingError): stops the calling function too, also
    # when the caller does not use -ErrorAction Stop.
    throw $errorRecord
}
