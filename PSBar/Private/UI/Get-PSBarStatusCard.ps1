function Get-PSBarStatusCard {
    <#
    .SYNOPSIS
        Turns the results of Test-PSBarEndpoint into what the host list of the tab Status shows.

    .DESCRIPTION
        A pure function, with its own tests. One object per host, with only
        text, in the order of the list: the problems first.

          HostName   the name of the host
          Kind       'Centrale host' or 'Verbruikspunt', with the status:
                     'Verbruikspunt - Warning'. A host without HostRole
                     (it did not answer) counts as a bar location
          Version    PSBarVersion, or else InstalledVersion, or '?'
          LastSync   LastSyncUtc in local time, or '-'
          Drift      DriftCount; '?' when the host did not answer, '-' when
                     the results have no DriftCount (before version 1.2.0)
          Message    the Issues joined with ' | '; 'Alles in orde.' for a
                     Healthy host without issues
          Tone       Danger, Warning or Normal: the colour of the message
                     (Get-PSBarStatusColor)

        Order: Unreachable, then Warning, then any other status, then
        Healthy; within each group by host name.

        With -ProblemsOnly the Healthy hosts are left out: the filter
        Problemen of the list.

    .PARAMETER Result
        The PSBar.EndpointStatus objects of Test-PSBarEndpoint.

    .PARAMETER ProblemsOnly
        Leave out the Healthy hosts.

    .EXAMPLE
        Get-PSBarStatusCard -Result (Test-PSBarEndpoint -IncludeCentral)

    .EXAMPLE
        Get-PSBarStatusCard -Result $results -ProblemsOnly
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSObject])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]]$Result,

        [switch]$ProblemsOnly
    )

    $rank = @{ Unreachable = 0; Warning = 1; Healthy = 3 }
    $cards = foreach ($item in @($Result)) {
        $status = [string]$item.Status
        if ($ProblemsOnly -and ($status -ieq 'Healthy')) { continue }

        $kind = 'Verbruikspunt'
        if ([string]$item.HostRole -ieq 'Central') { $kind = 'Centrale host' }

        $version = [string]$item.InstalledVersion
        if ($null -ne $item.PSObject.Properties['PSBarVersion']) { $version = [string]$item.PSBarVersion }
        if ([string]::IsNullOrWhiteSpace($version)) { $version = '?' }

        $lastSync = ConvertTo-PSBarUiLocalTime -Value $item.LastSyncUtc
        if ($lastSync -eq '') { $lastSync = '-' }

        $drift = '-'
        if ($null -ne $item.PSObject.Properties['DriftCount']) {
            $drift = '?'
            if (($null -ne $item.DriftCount) -and ($status -ine 'Unreachable')) { $drift = [string]$item.DriftCount }
        }

        $message = (@($item.Issues) | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) }) -join ' | '
        if (($message -eq '') -and ($status -ieq 'Healthy')) { $message = 'Alles in orde.' }

        $tone = 'Normal'
        $colour = Get-PSBarStatusColor -Status $status
        if (($colour -eq 'Danger') -or ($colour -eq 'Warning')) { $tone = $colour }

        $order = 2
        foreach ($key in $rank.Keys) { if ($status -ieq $key) { $order = $rank[$key] } }

        [PSCustomObject]@{
            HostName = [string]$item.HostName
            Kind     = "$kind - $status"
            Version  = $version
            LastSync = $lastSync
            Drift    = $drift
            Message  = $message
            Tone     = $tone
            Order    = $order
        }
    }
    @($cards) | Sort-Object -Property Order, HostName | Select-Object -Property HostName, Kind, Version, LastSync, Drift, Message, Tone
}
