function Write-PSBarEventLogEntry {
    <#
    .SYNOPSIS
        Writes a PSBar warning or error to the Windows Application event log.

    .DESCRIPTION
        Uses [System.Diagnostics.EventLog] instead of Write-EventLog, because
        Write-EventLog does not exist in PowerShell 7.

        Fixed event IDs, so monitoring can filter on them:
          2000  Warning
          3000  Error

        The event source must already exist (see Register-PSBarEventSource).
        This function never creates it, because that needs administrator
        rights. When the source does not exist, or cannot be checked, the
        event log is skipped with one verbose message and no error.

        A separate function, so tests can mock the event log call.

    .PARAMETER Source
        Event source name, from EventLogSource in the configuration.

    .PARAMETER Message
        Text of the event.

    .PARAMETER Level
        Warning or Error.

    .EXAMPLE
        Write-PSBarEventLogEntry -Source 'PSBar' -Message 'Endpoint PSBAR-CAFE unreachable' -Level Warning

        Writes event 2000 of type Warning under the source PSBar.
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Source,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Message,

        [Parameter(Mandatory = $true)]
        [ValidateSet('Warning', 'Error')]
        [string]$Level
    )

    if ($Level -eq 'Warning') {
        $entryType = [System.Diagnostics.EventLogEntryType]::Warning
        $eventId   = 2000
    }
    else {
        $entryType = [System.Diagnostics.EventLogEntryType]::Error
        $eventId   = 3000
    }

    # SourceExists searches all logs, including Security. A non-administrator
    # cannot read that log, so the check itself can throw.
    try {
        $sourceExists = [System.Diagnostics.EventLog]::SourceExists($Source)
    }
    catch {
        Write-Verbose "PSBar log: event source '$Source' could not be checked, event log skipped. $($_.Exception.Message)"
        return
    }
    if (-not $sourceExists) {
        Write-Verbose "PSBar log: event source '$Source' does not exist, event log skipped. Register it as administrator with Register-PSBarEventSource."
        return
    }

    # An event message is limited to about 31,000 characters.
    if ($Message.Length -gt 30000) {
        $Message = $Message.Substring(0, 30000) + ' ...'
    }

    try {
        [System.Diagnostics.EventLog]::WriteEntry($Source, $Message, $entryType, $eventId)
    }
    catch {
        Write-Warning "PSBar log: could not write to the event log: $($_.Exception.Message)"
    }
}
