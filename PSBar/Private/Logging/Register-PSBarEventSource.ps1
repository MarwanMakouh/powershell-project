function Register-PSBarEventSource {
    <#
    .SYNOPSIS
        Creates the PSBar event source in the Windows Application event log.

    .DESCRIPTION
        Creating an event source needs administrator rights, writing to an
        existing source does not. That is why Write-PSBarLog never creates the
        source itself, and this separate function does it once, during
        installation (it will be called by Install-PSBar).

        Steps:
          1. check that the session runs as administrator
          2. check whether the source already exists; if so, do nothing
          3. create the source in the Application log

        Windows can need a moment before a new source is usable; the first
        events are best written from a new PowerShell session.

    .PARAMETER Source
        Name of the event source. Default: EventLogSource from the
        configuration, or 'PSBar' when there is no configuration.

    .EXAMPLE
        Register-PSBarEventSource -Verbose

        Creates the event source from the configuration, or reports that it
        already exists.

    .EXAMPLE
        Register-PSBarEventSource -Source 'PSBar' -WhatIf

        Shows what would happen without creating anything.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([pscustomobject])]
    param (
        [ValidateNotNullOrEmpty()]
        [string]$Source
    )

    if (-not $PSBoundParameters.ContainsKey('Source')) {
        $Source = 'PSBar'
        try {
            $Source = (Get-PSBarConfig -ErrorAction Stop).EventLogSource
        }
        catch {
            Write-Verbose "No configuration available, using the default event source '$Source'."
        }
    }

    if (-not (Test-PSBarAdministrator)) {
        throw "Registering event source '$Source' requires administrator rights. Start PowerShell with 'Run as administrator'."
    }

    try {
        $sourceExists = [System.Diagnostics.EventLog]::SourceExists($Source)
    }
    catch {
        throw "Could not check event source '${Source}': $($_.Exception.Message)"
    }

    if ($sourceExists) {
        $logName = [System.Diagnostics.EventLog]::LogNameFromSourceName($Source, '.')
        if ($logName -ne 'Application') {
            Write-Warning "Event source '$Source' already exists, but in the '$logName' log instead of Application."
        }
        Write-Verbose "Event source '$Source' already exists in the $logName log."
        return [PSCustomObject]@{ Source = $Source; LogName = $logName; Created = $false }
    }

    if (-not $PSCmdlet.ShouldProcess('Application event log', "Register event source '$Source'")) {
        return
    }

    try {
        [System.Diagnostics.EventLog]::CreateEventSource($Source, 'Application')
    }
    catch {
        throw "Could not create event source '${Source}': $($_.Exception.Message)"
    }

    Write-PSBarLog -Message "Registered event source '$Source' in the Application log." -Level Info
    return [PSCustomObject]@{ Source = $Source; LogName = 'Application'; Created = $true }
}
