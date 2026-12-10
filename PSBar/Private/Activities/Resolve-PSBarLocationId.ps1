function Resolve-PSBarLocationId {
    <#
    .SYNOPSIS
        Returns the Id of a location, found by its exact name.

    .DESCRIPTION
        Looks up the Location row whose name is -Name, without regard to
        upper and lower case ('cafetaria' finds 'Cafetaria'). Wildcards are
        not used: a calendar entry must belong to one known location.

        Throws a clear error, with the known locations, when the name does
        not exist.

    .PARAMETER Name
        The name of the location, for example 'Cafetaria'.

    .EXAMPLE
        Resolve-PSBarLocationId -Name 'Cafetaria'

        Returns the Id (GUID text) of the cafetaria.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Name
    )

    $locations = @(Invoke-PSBarQuery -Query 'SELECT Id, Name FROM Location ORDER BY Name;')
    $match = @($locations | Where-Object { [string]$_.Name -ieq $Name.Trim() })
    if ($match.Count -eq 0) {
        $known = ($locations | ForEach-Object { $_.Name }) -join ', '
        if ([string]::IsNullOrEmpty($known)) { $known = '(none)' }
        throw "Location '$Name' does not exist. Known locations: $known."
    }
    [string]$match[0].Id
}
