function Get-PSBarSupplier {
    <#
    .SYNOPSIS
        Returns suppliers from the PSBar database.

    .DESCRIPTION
        Returns PSBar.Supplier objects, sorted by name. Filter by name
        (wildcards allowed, case-insensitive) or by Id. Without a filter,
        all suppliers are returned.

        Works on the central host and on an endpoint (after the catalog was
        imported there). Needs the role Teller.

    .PARAMETER Name
        Name or wildcard pattern, for example 'Brouwerij*'. Default: all.

    .PARAMETER Id
        The Id (GUID) of one supplier. Also accepted from the pipeline.

    .EXAMPLE
        Get-PSBarSupplier

        Returns all suppliers.

    .EXAMPLE
        Get-PSBarSupplier -Name 'Brouwerij*'

        Returns the suppliers whose name starts with 'Brouwerij'.

    .NOTES
        Role:     Teller.
        Runs on:  The central host or a bar location.
        Changes:  Nothing, it only reads.

    .LINK
        about_PSBar
    #>
    [CmdletBinding(DefaultParameterSetName = 'Name')]
    [OutputType('PSBar.Supplier')]
    param (
        [Parameter(ParameterSetName = 'Name', Position = 0)]
        [ValidateNotNullOrEmpty()]
        [SupportsWildcards()]
        [string]$Name = '*',

        [Parameter(ParameterSetName = 'Id', Mandatory = $true, ValueFromPipelineByPropertyName = $true)]
        [guid]$Id
    )

    begin {
        Assert-PSBarPermission -Role Teller
    }

    process {
        $query = 'SELECT Id, Name, Email, LeadTimeDays, ReviewDays FROM Supplier'
        $parameters = @{}
        if ($PSCmdlet.ParameterSetName -eq 'Id') {
            $query += ' WHERE Id = @Id'
            $parameters.Id = $Id.ToString()
        }
        $query += ' ORDER BY Name;'

        $rows = @(Invoke-PSBarQuery -Query $query -SqlParameters $parameters)

        # Wildcards are matched in PowerShell with -like: the same rules as
        # everywhere else in PowerShell, and no value ends up in the SQL text.
        $rows |
            Where-Object { $_.Name -like $Name } |
            ConvertTo-PSBarSupplier
    }
}
