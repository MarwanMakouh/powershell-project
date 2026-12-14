function ConvertTo-PSBarUiLocalTime {
    <#
    .SYNOPSIS
        Turns a UTC time of PSBar into a short local time for the dashboard.

    .DESCRIPTION
        PSBar keeps every time in UTC, as ISO 8601 text such as
        '2026-12-14T09:30:00Z'. A person reads local time, so the dashboard
        shows it as 'dd-MM-yyyy HH:mm' in the time zone of this computer. A
        DateTime is accepted too: one without a kind counts as UTC, like the
        stored text.

        Returns an empty text for $null, an empty value or a text that is not
        a time, so a cell simply stays empty.

    .PARAMETER Value
        The UTC time: ISO 8601 text or a DateTime.

    .EXAMPLE
        ConvertTo-PSBarUiLocalTime -Value '2026-12-14T09:30:00Z'

        Returns '14-12-2026 10:30' in Belgium (UTC+1 in winter).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [object]$Value
    )

    if (($null -eq $Value) -or ($Value -is [DBNull])) { return '' }
    if ($Value -is [datetime]) {
        $utc = $Value
        if ($utc.Kind -eq [DateTimeKind]::Unspecified) { $utc = [datetime]::SpecifyKind($utc, [DateTimeKind]::Utc) }
        return $utc.ToUniversalTime().ToLocalTime().ToString('dd-MM-yyyy HH:mm', [Globalization.CultureInfo]::InvariantCulture)
    }
    $text = ([string]$Value).Trim()
    if ($text -eq '') { return '' }
    $parsed = [datetime]::MinValue
    $styles = [Globalization.DateTimeStyles]'AdjustToUniversal, AssumeUniversal'
    if (-not [datetime]::TryParse($text, [Globalization.CultureInfo]::InvariantCulture, $styles, [ref]$parsed)) { return '' }
    $parsed.ToLocalTime().ToString('dd-MM-yyyy HH:mm', [Globalization.CultureInfo]::InvariantCulture)
}
