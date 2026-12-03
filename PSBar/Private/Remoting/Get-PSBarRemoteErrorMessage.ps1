function Get-PSBarRemoteErrorMessage {
    <#
    .SYNOPSIS
        Finds the error message of one host among the errors of a remoting call.

    .DESCRIPTION
        Invoke-Command and New-PSSession with several computers write one
        error per host that failed, and go on with the other hosts. This
        helper finds the error that belongs to one host:
          - remote errors carry the host in OriginInfo.PSComputerName
          - connection errors carry it in TargetObject, or in the message

        When there is exactly one error and one host, that error is used.
        Returns -Default when no error matches.

    .PARAMETER ErrorRecord
        The errors collected with -ErrorVariable (may be empty or $null).

    .PARAMETER HostName
        The host to find the error for.

    .PARAMETER HostCount
        The number of hosts in the remoting call.

    .PARAMETER Default
        Text to return when no error matches.

    .EXAMPLE
        Get-PSBarRemoteErrorMessage -ErrorRecord $remoteErrors -HostName 'PSBAR-CAFE' -HostCount 2

        Returns the message of the error of PSBAR-CAFE.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]]$ErrorRecord,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$HostName,

        [ValidateRange(1, 10000)]
        [int]$HostCount = 1,

        [string]$Default = 'no answer from the host.'
    )

    $records = @($ErrorRecord | Where-Object { $null -ne $_ })
    foreach ($record in $records) {
        $target = ''
        if ($record.PSObject.Properties['OriginInfo'] -and $record.OriginInfo) {
            $target = [string]$record.OriginInfo.PSComputerName
        }
        if ([string]::IsNullOrEmpty($target)) {
            $target = [string]$record.TargetObject
        }
        $message = [string]$record.Exception.Message
        if (($target -eq $HostName) -or ($message -like "*$HostName*")) {
            return $message
        }
    }
    if (($records.Count -eq 1) -and ($HostCount -eq 1)) {
        return [string]$records[0].Exception.Message
    }
    return $Default
}
