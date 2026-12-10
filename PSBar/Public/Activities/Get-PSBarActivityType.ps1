function Get-PSBarActivityType {
    <#
    .SYNOPSIS
        Returns the types of activity from the central database.

    .DESCRIPTION
        Returns PSBar.ActivityType objects (Id, Name, DefaultFactor), sorted
        by name. Filter by name (wildcards allowed, case-insensitive) or by
        Id. Without a filter, every type is returned.

    .PARAMETER Name
        Name or wildcard pattern, for example 'F*'. Default: all.

    .PARAMETER Id
        The Id (GUID) of one type. Also accepted from the pipeline.

    .EXAMPLE
        Get-PSBarActivityType

        Returns every activity type.

    .EXAMPLE
        Get-PSBarActivityType -Name 'Feest'

        Returns the type Feest, with its default factor.

    .NOTES
        Role:     Manager.
        Runs on:  The central host.
        Changes:  Nothing, it only reads.

    .LINK
        about_PSBar
    #>
    [CmdletBinding(DefaultParameterSetName = 'Name')]
    [OutputType('PSBar.ActivityType')]
    param (
        [Parameter(ParameterSetName = 'Name', Position = 0)]
        [ValidateNotNullOrEmpty()]
        [SupportsWildcards()]
        [string]$Name = '*',

        [Parameter(ParameterSetName = 'Id', Mandatory = $true, ValueFromPipelineByPropertyName = $true)]
        [guid]$Id
    )

    begin {
        Assert-PSBarHostRole -HostRole Central -Reason 'The activity calendar is managed centrally.'
        Assert-PSBarPermission -Role Manager
    }

    process {
        $query = 'SELECT Id, Name, DefaultFactor FROM ActivityType'
        $parameters = @{}
        if ($PSCmdlet.ParameterSetName -eq 'Id') {
            $query += ' WHERE Id = @Id'
            $parameters.Id = $Id.ToString()
        }
        $query += ' ORDER BY Name;'

        $rows = @(Invoke-PSBarQuery -Query $query -SqlParameters $parameters)

        # Wildcards are matched in PowerShell with -like, so no value ends up
        # in the SQL text.
        $rows |
            Where-Object { $_.Name -like $Name } |
            ConvertTo-PSBarActivityType
    }
}
