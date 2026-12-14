function Get-PSBarStatusColor {
    <#
    .SYNOPSIS
        Returns the colour name for a status of Test-PSBarEndpoint.

    .DESCRIPTION
        A pure function for the tab Status, with its own tests. The names are
        names of System.Drawing.Color, light enough to read black text on:

          Healthy      LightGreen   green: nothing to do
          Warning      Orange       orange: look at the issues
          Unreachable  LightCoral   red: the host did not answer

        Case-insensitive. Any other status, or none, gives an empty text: no
        colour.

    .PARAMETER Status
        The Status of a PSBar.EndpointStatus object.

    .EXAMPLE
        [System.Drawing.Color]::FromName((Get-PSBarStatusColor -Status 'Warning'))
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Status
    )

    switch ($Status) {
        'Healthy'     { return 'LightGreen' }
        'Warning'     { return 'Orange' }
        'Unreachable' { return 'LightCoral' }
        default       { return '' }
    }
}
