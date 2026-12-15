function Get-PSBarStatusColor {
    <#
    .SYNOPSIS
        Returns the name of the theme colour for a status of Test-PSBarEndpoint.

    .DESCRIPTION
        A pure function for the tab Status, with its own tests. The names are
        colours of Get-PSBarUiTheme, light enough to read dark text on:

          Healthy      Success   green: nothing to do
          Warning      Warning   orange: look at the issues
          Unreachable  Danger    red: the host did not answer

        Case-insensitive. Any other status, or none, gives an empty text: no
        colour.

    .PARAMETER Status
        The Status of a PSBar.EndpointStatus object.

    .EXAMPLE
        Get-PSBarUiColor -Name (Get-PSBarStatusColor -Status 'Warning')

    .EXAMPLE
        Get-PSBarStatusColor -Status 'Unreachable'

        Returns 'Danger'.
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
        'Healthy'     { return 'Success' }
        'Warning'     { return 'Warning' }
        'Unreachable' { return 'Danger' }
        default       { return '' }
    }
}
