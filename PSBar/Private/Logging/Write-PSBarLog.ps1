function Write-PSBarLog {
    <#
    .SYNOPSIS
        Writes a message to the PSBar log file and to the matching stream.

    .DESCRIPTION
        Every message is sent to the matching PowerShell stream:
          Debug   -> Write-Debug     (shown with -Debug)
          Info    -> Write-Verbose   (shown with -Verbose)
          Warning -> Write-Warning
          Error   -> no stream: the caller decides whether to throw an error,
                     otherwise the same error would be shown twice.

        When the level is equal to or higher than LogLevel in the
        configuration, the message is also written as one line to the daily
        log file psbar-YYYY-MM-DD.log (UTC date) in LogPath, in UTF-8.
        The log folder is created when it does not exist.

        Warning and Error messages that pass LogLevel also go to the Windows
        Application event log, under the source EventLogSource (event ID 2000
        for Warning, 3000 for Error). When that source does not exist, the
        event log is skipped without error; Write-PSBarLog never creates it,
        because that needs administrator rights (see
        Register-PSBarEventSource).

        Line format, tab-separated:
          <UTC time ISO 8601> <level> <user> <computer> <source> <message>

        Logging never makes the calling action fail. When the log file cannot
        be written, this function gives one warning instead of an error. When
        there is no configuration, only the streams are used.

        Important: Get-PSBarConfig must never call Write-PSBarLog, because
        Write-PSBarLog calls Get-PSBarConfig.

    .PARAMETER Message
        The message. Also accepted from the pipeline.

    .PARAMETER Level
        Debug, Info, Warning or Error. Default: Info.

    .PARAMETER Source
        Where the message comes from. Default: the name of the calling
        function.

    .EXAMPLE
        Write-PSBarLog -Message 'Synchronization started' -Level Info

        Logs an Info line with the calling function as source.

    .EXAMPLE
        'first', 'second' | Write-PSBarLog -Level Debug -Source 'Test'

        Logs two Debug lines.
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true, ValueFromPipeline = $true, Position = 0)]
        [ValidateNotNullOrEmpty()]
        [string]$Message,

        [ValidateSet('Debug', 'Info', 'Warning', 'Error')]
        [string]$Level = 'Info',

        [ValidateNotNullOrEmpty()]
        [string]$Source
    )

    begin {
        # In Windows PowerShell 5.1 -Debug sets DebugPreference to Inquire,
        # which would ask for confirmation on every Write-Debug.
        if ($DebugPreference -eq 'Inquire') {
            $DebugPreference = 'Continue'
        }

        if (-not $PSBoundParameters.ContainsKey('Source')) {
            # Frame 0 is this function, frame 1 is the caller. Command is the
            # function name; strip a block suffix such as '<Process>'.
            $callers = @(Get-PSCallStack)
            $Source = 'PSBar'
            if ($callers.Count -gt 1) {
                $callerName = $callers[1].Command -replace '<[^>]*>$', ''
                if (-not [string]::IsNullOrWhiteSpace($callerName)) {
                    $Source = $callerName
                }
            }
        }

        $levelRank = @{ Debug = 0; Info = 1; Warning = 2; Error = 3 }
        $user      = '{0}\{1}' -f [Environment]::UserDomainName, [Environment]::UserName
        $computer  = [Environment]::MachineName

        # Without a configuration there is no log file; the streams still work.
        $config = $null
        try {
            $config = Get-PSBarConfig -ErrorAction Stop -WarningAction SilentlyContinue
        }
        catch {
            Write-Verbose "PSBar log: no configuration available, logging to the streams only. $($_.Exception.Message)"
        }

        $minimumRank = $levelRank['Info']
        if (($null -ne $config) -and $levelRank.ContainsKey([string]$config.LogLevel)) {
            $minimumRank = $levelRank[[string]$config.LogLevel]
        }
    }

    process {
        # --- Stream -------------------------------------------------------------------
        switch ($Level) {
            'Debug'   { Write-Debug -Message "[$Source] $Message" }
            'Info'    { Write-Verbose -Message "[$Source] $Message" }
            'Warning' { Write-Warning -Message "[$Source] $Message" }
            'Error'   { }  # deliberately no Write-Error, see the help
        }

        if (($null -eq $config) -or ($levelRank[$Level] -lt $minimumRank)) {
            return
        }

        # --- Log file -------------------------------------------------------------------
        # One line per message: tabs and line breaks in the text become spaces.
        $now       = [DateTime]::UtcNow
        $cleanText = $Message -replace '[\t\r\n]+', ' '
        $line = @(
            $now.ToString('yyyy-MM-ddTHH:mm:ss.fffZ', [Globalization.CultureInfo]::InvariantCulture)
            $Level.ToUpperInvariant()
            $user
            $computer
            $Source
            $cleanText
        ) -join "`t"

        try {
            $logFolder = [string]$config.LogPath
            if (-not (Test-Path -Path $logFolder -PathType Container)) {
                $null = New-Item -Path $logFolder -ItemType Directory -Force -Confirm:$false -ErrorAction Stop
            }
            $logFile = Join-Path -Path $logFolder -ChildPath ('psbar-{0}.log' -f $now.ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture))
            Add-Content -Path $logFile -Value $line -Encoding UTF8 -Confirm:$false -ErrorAction Stop
        }
        catch {
            Write-Warning "PSBar log: could not write to the log file: $($_.Exception.Message)"
        }

        # --- Event log ----------------------------------------------------------------
        if ((($Level -eq 'Warning') -or ($Level -eq 'Error')) -and
            -not [string]::IsNullOrWhiteSpace([string]$config.EventLogSource)) {
            $eventText = "$Message`r`n`r`nSource: $Source`r`nUser: $user`r`nComputer: $computer"
            Write-PSBarEventLogEntry -Source ([string]$config.EventLogSource) -Message $eventText -Level $Level
        }
    }
}
