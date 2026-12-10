function ConvertTo-PSBarActivityType {
    <#
    .SYNOPSIS
        Turns an ActivityType row into a PSBar.ActivityType object.

    .DESCRIPTION
        Gives every property a fixed type, so the output looks the same
        whatever the database returned (for example a REAL as Double).

    .PARAMETER Row
        A row with Id, Name and DefaultFactor. Also from the pipeline.

    .EXAMPLE
        Invoke-PSBarQuery -Query 'SELECT Id, Name, DefaultFactor FROM ActivityType;' | ConvertTo-PSBarActivityType

        Returns every activity type as a PSBar.ActivityType object.
    #>
    [CmdletBinding()]
    [OutputType('PSBar.ActivityType')]
    param (
        [Parameter(Mandatory = $true, ValueFromPipeline = $true)]
        [ValidateNotNull()]
        [object]$Row
    )

    process {
        [PSCustomObject]@{
            PSTypeName    = 'PSBar.ActivityType'
            Id            = [string]$Row.Id
            Name          = [string]$Row.Name
            DefaultFactor = [double]$Row.DefaultFactor
        }
    }
}
