function ConvertTo-PSBarEndpointConfigText {
    <#
    .SYNOPSIS
        Writes the configuration of an endpoint as the text of its .psd1 file.

    .DESCRIPTION
        One place for the text of PSBar.config.psd1 on a bar location, used by
        Install-PSBar (which writes the file) and by Get-PSBarDesiredState
        (which describes what the file must contain):

          - four comment lines: what the file is, when and by whom it was
            written, and that it must not hold passwords
          - the configuration itself, from ConvertTo-PSBarPsd1

        The comment lines hold the time of writing, so two texts of the same
        configuration differ there. Get-PSBarConfigurationHash leaves the
        comment lines out, so they give the same hash.

    .PARAMETER Config
        The endpoint configuration, from Get-PSBarEndpointConfig.

    .PARAMETER WrittenUtc
        The time in the comment line. Default: now, in UTC.

    .EXAMPLE
        $text = ConvertTo-PSBarEndpointConfigText -Config $endpointConfig

        Returns the text of the configuration file of one bar location.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [System.Collections.IDictionary]$Config,

        [datetime]$WrittenUtc = [DateTime]::UtcNow
    )

    $newLine = [Environment]::NewLine
    $written = $WrittenUtc.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture)
    $header = @(
        '# PSBar configuration of this bar location'
        "# Written by Install-PSBar from the central host on $written."
        '# Install-PSBar overwrites this file; change the central configuration instead.'
        '# Never put passwords in this file.'
    ) -join $newLine
    $header + $newLine + (ConvertTo-PSBarPsd1 -InputObject $Config) + $newLine
}
