function Get-PSBarUiLatestTime {
    <#
    .SYNOPSIS
        Returns the latest of a set of UTC times, as local time for the dashboard.

    .DESCRIPTION
        A pure function for the summary bar. Every value can be a [datetime]
        or an ISO 8601 text, as the cmdlets return them; empty values,
        DBNull and text that is no time are skipped. The latest one is shown
        with ConvertTo-PSBarUiLocalTime (dd-MM-yyyy HH:mm in the time of this
        computer). Without any time: '-'.

    .PARAMETER Value
        The UTC times, for example the LastCountUtc of every stock line.

    .EXAMPLE
        Get-PSBarUiLatestTime -Value '2026-12-14T21:10:00Z', '2026-12-13T21:00:00Z'

        Returns '14-12-2026 22:10' on a computer in Belgian time.

    .EXAMPLE
        Get-PSBarUiLatestTime -Value @()

        Returns '-'.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]]$Value
    )

    $latest = $null
    $styles = [Globalization.DateTimeStyles]'AdjustToUniversal, AssumeUniversal'
    foreach ($item in @($Value)) {
        if (($null -eq $item) -or ($item -is [DBNull])) { continue }
        $time = $null
        if ($item -is [datetime]) {
            $time = $item
            if ($time.Kind -eq [DateTimeKind]::Unspecified) { $time = [datetime]::SpecifyKind($time, [DateTimeKind]::Utc) }
            $time = $time.ToUniversalTime()
        }
        else {
            $parsed = [datetime]::MinValue
            if ([datetime]::TryParse(([string]$item).Trim(), [Globalization.CultureInfo]::InvariantCulture, $styles, [ref]$parsed)) { $time = $parsed }
        }
        if (($null -ne $time) -and (($null -eq $latest) -or ($time -gt $latest))) { $latest = $time }
    }
    if ($null -eq $latest) { return '-' }
    ConvertTo-PSBarUiLocalTime -Value ([datetime]::SpecifyKind($latest, [DateTimeKind]::Utc))
}
