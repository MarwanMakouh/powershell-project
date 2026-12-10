function ConvertTo-PSBarUtcText {
    <#
    .SYNOPSIS
        Converts a DateTime to the UTC text that PSBar stores, for example
        2026-12-20T13:00:00Z.

    .DESCRIPTION
        A pure function: no database, no configuration. The result is
        ISO 8601 in UTC with a fixed layout, so comparing the text compares
        the moments.

        What the time means depends on its Kind:
          Utc          used as it is
          Local        converted to UTC (for example a value from Get-Date)
          Unspecified  a time without a time zone, as PowerShell makes from
                       text such as '2026-12-20 14:00' in a CSV file. It is
                       read as -UnspecifiedKind says: Local (default) means
                       the local time of this computer, Utc means UTC.

        Seconds are kept; fractions of a second are dropped.

    .PARAMETER DateTime
        The moment to convert.

    .PARAMETER UnspecifiedKind
        How to read a time without a time zone: Local (default) or Utc.

    .EXAMPLE
        ConvertTo-PSBarUtcText -DateTime ([datetime]'2026-12-20 14:00')

        On a computer in Belgian winter time: '2026-12-20T13:00:00Z'.

    .EXAMPLE
        ConvertTo-PSBarUtcText -DateTime ([datetime]'2026-12-20 14:00') -UnspecifiedKind Utc

        Returns '2026-12-20T14:00:00Z'.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [datetime]$DateTime,

        [ValidateSet('Local', 'Utc')]
        [string]$UnspecifiedKind = 'Local'
    )

    $utc = switch ($DateTime.Kind) {
        'Utc'   { $DateTime }
        'Local' { $DateTime.ToUniversalTime() }
        default {
            if ($UnspecifiedKind -eq 'Utc') {
                [DateTime]::SpecifyKind($DateTime, [DateTimeKind]::Utc)
            }
            else {
                [DateTime]::SpecifyKind($DateTime, [DateTimeKind]::Local).ToUniversalTime()
            }
        }
    }
    $utc.ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture)
}
