function Resolve-PSBarActivityTypeId {
    <#
    .SYNOPSIS
        Returns the Id of an activity type, found by its exact name.

    .DESCRIPTION
        Looks up the ActivityType row whose name is -Name, without regard to
        upper and lower case ('feest' finds 'Feest'). Throws a clear error,
        with the known types and how to add one, when it does not exist.

    .PARAMETER Name
        The name of the activity type, for example 'Feest'.

    .EXAMPLE
        Resolve-PSBarActivityTypeId -Name 'Feest'

        Returns the Id (GUID text) of the type Feest.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Name
    )

    $types = @(Invoke-PSBarQuery -Query 'SELECT Id, Name FROM ActivityType ORDER BY Name;')
    $match = @($types | Where-Object { [string]$_.Name -ieq $Name.Trim() })
    if ($match.Count -eq 0) {
        $known = ($types | ForEach-Object { $_.Name }) -join ', '
        if ([string]::IsNullOrEmpty($known)) { $known = '(none)' }
        throw "Activity type '$Name' does not exist. Known types: $known. Add it with New-PSBarActivityType."
    }
    [string]$match[0].Id
}
