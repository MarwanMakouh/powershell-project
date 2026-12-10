function Get-PSBarActivity {
    <#
    .SYNOPSIS
        Returns activities from the calendar, in order of their start.

    .DESCRIPTION
        Returns PSBar.Activity objects with Name, Type, StartUtc, EndUtc,
        Location, AllLocations, Notes, Id, ActivityTypeId and LocationId,
        sorted by start. An activity for all locations has AllLocations $true
        and an empty Location.

        The filters can be combined:

          -From, -To  only the activities that overlap this period: they end
                      after -From and start before -To. A date without a
                      time means midnight local time, so -To '2027-01-01'
                      includes the whole of 31 December.
          -Location   only the activities of the matching locations, AND the
                      activities for all locations, because those apply
                      there too. Wildcards allowed.
          -Type       only the activities of the matching types. Wildcards
                      allowed.

    .PARAMETER From
        Start of the period.

    .PARAMETER To
        End of the period.

    .PARAMETER Location
        Name of a location, wildcards allowed, for example 'Caf*'.

    .PARAMETER Type
        Name of an activity type, wildcards allowed, for example 'Feest'.

    .PARAMETER Id
        The Id (GUID) of one activity. Also accepted from the pipeline.

    .EXAMPLE
        Get-PSBarActivity -From (Get-Date) -To (Get-Date).AddDays(14)

        Shows the activities of the next two weeks.

    .EXAMPLE
        Get-PSBarActivity -Location 'Cafetaria' -Type 'Feest'

        Shows the parties in the cafetaria, and the parties for all
        locations.

    .NOTES
        Role:     Manager.
        Runs on:  The central host.
        Changes:  Nothing, it only reads.

    .LINK
        about_PSBar
    #>
    [CmdletBinding(DefaultParameterSetName = 'Filter')]
    [OutputType('PSBar.Activity')]
    param (
        [Parameter(ParameterSetName = 'Filter')]
        [datetime]$From,

        [Parameter(ParameterSetName = 'Filter')]
        [datetime]$To,

        [Parameter(ParameterSetName = 'Filter')]
        [ValidateNotNullOrEmpty()]
        [SupportsWildcards()]
        [string]$Location,

        [Parameter(ParameterSetName = 'Filter')]
        [ValidateNotNullOrEmpty()]
        [SupportsWildcards()]
        [string]$Type,

        [Parameter(ParameterSetName = 'Id', Mandatory = $true, ValueFromPipelineByPropertyName = $true)]
        [guid]$Id
    )

    begin {
        Assert-PSBarHostRole -HostRole Central -Reason 'The activity calendar is managed centrally.'
        Assert-PSBarPermission -Role Manager
    }

    process {
        $query = @'
SELECT a.Id, a.Name, a.ActivityTypeId, t.Name AS TypeName, a.LocationId, l.Name AS LocationName,
       a.StartUtc, a.EndUtc, a.Notes
  FROM Activity a
  JOIN ActivityType t ON t.Id = a.ActivityTypeId
  LEFT JOIN Location l ON l.Id = a.LocationId
'@
        # Fixed pieces of SQL; every value is a parameter.
        $conditions = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $parameters = @{}
        if ($PSCmdlet.ParameterSetName -eq 'Id') {
            $conditions.Add('a.Id = @Id')
            $parameters.Id = $Id.ToString()
        }
        if ($PSBoundParameters.ContainsKey('From')) {
            $conditions.Add('a.EndUtc > @From')
            $parameters.From = ConvertTo-PSBarUtcText -DateTime $From
        }
        if ($PSBoundParameters.ContainsKey('To')) {
            $conditions.Add('a.StartUtc < @To')
            $parameters.To = ConvertTo-PSBarUtcText -DateTime $To
        }
        if ($conditions.Count -gt 0) {
            $query += ' WHERE ' + ($conditions -join ' AND ')
        }
        $query += ' ORDER BY a.StartUtc, a.Name;'

        $rows = @(Invoke-PSBarQuery -Query $query -SqlParameters $parameters)

        # Wildcards are matched in PowerShell with -like. An activity for all
        # locations has no LocationName and is kept by the location filter.
        if ($PSBoundParameters.ContainsKey('Location')) {
            $rows = @($rows | Where-Object {
                    ($null -eq $_.LocationId) -or ($_.LocationId -is [DBNull]) -or ([string]$_.LocationName -like $Location)
                })
        }
        if ($PSBoundParameters.ContainsKey('Type')) {
            $rows = @($rows | Where-Object { [string]$_.TypeName -like $Type })
        }

        $rows | ConvertTo-PSBarActivity
    }
}
