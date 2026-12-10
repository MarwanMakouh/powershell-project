function New-PSBarActivityType {
    <#
    .SYNOPSIS
        Creates a new type of activity, such as a party or a sports day.

    .DESCRIPTION
        Adds a row to the ActivityType table and returns it as a
        PSBar.ActivityType object. An activity in the calendar always has a
        type.

        DefaultFactor is how much the consumption changes during an activity
        of this type, before PSBar has learned it from the history: 1.5 means
        50 percent more than normal, 0.5 half. Later, the factor learned per
        product category replaces it.

        Every parameter can come from the pipeline by property name, so a CSV
        file with the columns Name and DefaultFactor can be imported with
        Import-Csv types.csv | New-PSBarActivityType. A row that fails (for
        example a name that exists already) gives an error for that row; the
        other rows are still created.

    .PARAMETER Name
        Name of the type, 2 to 60 characters, for example 'Feest'. Must be
        unique; upper and lower case do not count.

    .PARAMETER DefaultFactor
        The factor to start from, greater than 0 (0.01 to 100). Default: 1.5.

    .EXAMPLE
        New-PSBarActivityType -Name 'Feest' -DefaultFactor 2

        Creates the type Feest: twice the normal consumption until PSBar has
        learned better.

    .EXAMPLE
        Import-Csv .\activiteitstypes.csv | New-PSBarActivityType -WhatIf

        Shows which types from the CSV file would be created.

    .NOTES
        Role:     Manager.
        Runs on:  The central host.
        Changes:  Adds an ActivityType row to the central database.

        The types reach the bar locations with the catalog (Sync-PSBarData).

    .LINK
        about_PSBar
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType('PSBar.ActivityType')]
    param (
        [Parameter(Mandatory = $true, ValueFromPipelineByPropertyName = $true)]
        [ValidateLength(2, 60)]
        [string]$Name,

        [Parameter(ValueFromPipelineByPropertyName = $true)]
        [ValidateRange(0.01, 100)]
        [double]$DefaultFactor = 1.5
    )

    begin {
        Assert-PSBarHostRole -HostRole Central -Reason 'The activity calendar is managed centrally.'
        Assert-PSBarPermission -Role Manager
    }

    process {
        $Name = $Name.Trim()
        if (-not $PSCmdlet.ShouldProcess($Name, "Create activity type with default factor $DefaultFactor")) {
            return
        }

        $typeId = [guid]::NewGuid().ToString()
        try {
            $null = Invoke-PSBarQuery -As NonQuery `
                -Query 'INSERT INTO ActivityType (Id, Name, DefaultFactor) VALUES (@Id, @Name, @DefaultFactor);' `
                -SqlParameters @{ Id = $typeId; Name = $Name; DefaultFactor = $DefaultFactor }
        }
        catch {
            # One failing row must not stop the rest of the pipeline.
            $reason = $_.Exception.Message
            if ($reason -match 'UNIQUE') { $reason = "an activity type with the name '$Name' exists already" }
            Write-Error -Message "Could not create activity type '$Name': $reason" -Category WriteError -TargetObject $Name
            return
        }

        Write-PSBarLog -Message "Created activity type '$Name' ($typeId) with default factor $DefaultFactor." -Level Info
        Get-PSBarActivityType -Id $typeId
    }
}
