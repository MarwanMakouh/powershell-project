function ConvertTo-PSBarActivity {
    <#
    .SYNOPSIS
        Turns an Activity row, joined with its type and location, into a
        PSBar.Activity object.

    .DESCRIPTION
        Expects the columns of the query in Get-PSBarActivity: Id, Name,
        ActivityTypeId, TypeName, LocationId, LocationName, StartUtc, EndUtc
        and Notes.

        An activity without LocationId applies to every location: then
        AllLocations is $true and Location and LocationId are empty.

    .PARAMETER Row
        The joined row. Also from the pipeline.

    .EXAMPLE
        $rows | ConvertTo-PSBarActivity

        Returns every row as a PSBar.Activity object.
    #>
    [CmdletBinding()]
    [OutputType('PSBar.Activity')]
    param (
        [Parameter(Mandatory = $true, ValueFromPipeline = $true)]
        [ValidateNotNull()]
        [object]$Row
    )

    process {
        $allLocations = ($null -eq $Row.LocationId) -or ($Row.LocationId -is [DBNull]) -or ([string]$Row.LocationId -eq '')
        $location   = $null
        $locationId = $null
        if (-not $allLocations) {
            $location   = [string]$Row.LocationName
            $locationId = [string]$Row.LocationId
        }
        $notes = $null
        if (($null -ne $Row.Notes) -and -not ($Row.Notes -is [DBNull])) { $notes = [string]$Row.Notes }

        [PSCustomObject]@{
            PSTypeName     = 'PSBar.Activity'
            Id             = [string]$Row.Id
            Name           = [string]$Row.Name
            Type           = [string]$Row.TypeName
            StartUtc       = [string]$Row.StartUtc
            EndUtc         = [string]$Row.EndUtc
            Location       = $location
            AllLocations   = $allLocations
            Notes          = $notes
            ActivityTypeId = [string]$Row.ActivityTypeId
            LocationId     = $locationId
        }
    }
}
