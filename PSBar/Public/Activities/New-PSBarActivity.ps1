function New-PSBarActivity {
    <#
    .SYNOPSIS
        Adds an activity to the calendar, for one location or for all.

    .DESCRIPTION
        Adds a row to the Activity table and returns it as a PSBar.Activity
        object. An activity has a type (New-PSBarActivityType), a start and
        an end, and a location. Without -Location, or with an empty one, the
        activity applies to every location, for example a party in the whole
        care home.

        -Start and -End are stored in UTC. A time from Get-Date is converted;
        a time without a time zone, as in a CSV file ('2026-12-20 14:00'), is
        read as the local time of this computer, because that is how people
        write the time of an activity. Write dates in a CSV file as
        yyyy-MM-dd HH:mm, so they do not depend on the regional settings. A
        date without a time means midnight. -End must be after -Start.

        Every parameter can come from the pipeline by property name, so a CSV
        file with the columns Name, Type, Start, End, Location and Notes can
        be imported with Import-Csv activiteiten.csv | New-PSBarActivity. A row
        that fails (an unknown type or location, an end before the start)
        gives an error for that row; the other rows are still added.

    .PARAMETER Name
        Name of the activity, 2 to 100 characters, for example
        'Kerstfeest'.

    .PARAMETER Type
        Name of an existing activity type, for example 'Feest'.

    .PARAMETER Start
        When the activity starts.

    .PARAMETER End
        When the activity ends; after -Start.

    .PARAMETER Location
        Name of the location, for example 'Cafetaria'. Omitted or empty: all
        locations.

    .PARAMETER Notes
        Optional remark, up to 500 characters.

    .EXAMPLE
        New-PSBarActivity -Name 'Kerstfeest' -Type 'Feest' -Start '2026-12-20 14:00' -End '2026-12-20 18:00' -Location 'Cafetaria'

        Adds a Christmas party in the cafetaria, from 14:00 to 18:00 local
        time.

    .EXAMPLE
        Import-Csv .\activiteiten.csv | New-PSBarActivity -WhatIf

        Shows which activities from the CSV file would be added. An empty
        Location column means all locations.

    .NOTES
        Role:     Manager.
        Runs on:  The central host.
        Changes:  Adds an Activity row to the central database.

        The activity reaches the bar locations it applies to with the
        catalog (Sync-PSBarData).

    .LINK
        about_PSBar
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType('PSBar.Activity')]
    param (
        [Parameter(Mandatory = $true, ValueFromPipelineByPropertyName = $true)]
        [ValidateLength(2, 100)]
        [string]$Name,

        [Parameter(Mandatory = $true, ValueFromPipelineByPropertyName = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Type,

        [Parameter(Mandatory = $true, ValueFromPipelineByPropertyName = $true)]
        [datetime]$Start,

        [Parameter(Mandatory = $true, ValueFromPipelineByPropertyName = $true)]
        [datetime]$End,

        [Parameter(ValueFromPipelineByPropertyName = $true)]
        [AllowEmptyString()]
        [AllowNull()]
        [string]$Location,

        [Parameter(ValueFromPipelineByPropertyName = $true)]
        [AllowEmptyString()]
        [AllowNull()]
        [ValidateLength(0, 500)]
        [string]$Notes
    )

    begin {
        Assert-PSBarHostRole -HostRole Central -Reason 'The activity calendar is managed centrally.'
        Assert-PSBarPermission -Role Manager
    }

    process {
        $Name = $Name.Trim()
        $startText = ConvertTo-PSBarUtcText -DateTime $Start
        $endText   = ConvertTo-PSBarUtcText -DateTime $End
        if ($endText -le $startText) {
            Write-Error -Message "Activity '$Name': the end ($endText) must be after the start ($startText)." -Category InvalidArgument -TargetObject $Name
            return
        }

        try {
            $typeId = Resolve-PSBarActivityTypeId -Name $Type
            $locationId = $null
            $where = 'all locations'
            if (-not [string]::IsNullOrWhiteSpace($Location)) {
                $locationId = Resolve-PSBarLocationId -Name $Location
                $where = $Location.Trim()
            }
        }
        catch {
            Write-Error -Message "Could not add activity '$Name': $($_.Exception.Message)" -Category ObjectNotFound -TargetObject $Name
            return
        }

        if (-not $PSCmdlet.ShouldProcess("$Name ($startText - $endText, $where)", 'Add activity')) {
            return
        }

        $activityId = [guid]::NewGuid().ToString()
        try {
            $null = Invoke-PSBarQuery -As NonQuery -Query @'
INSERT INTO Activity (Id, ActivityTypeId, LocationId, Name, StartUtc, EndUtc, Notes)
VALUES (@Id, @ActivityTypeId, @LocationId, @Name, @StartUtc, @EndUtc, @Notes);
'@ -SqlParameters @{
                Id             = $activityId
                ActivityTypeId = $typeId
                LocationId     = (ConvertTo-PSBarDbValue -Value $locationId)
                Name           = $Name
                StartUtc       = $startText
                EndUtc         = $endText
                Notes          = (ConvertTo-PSBarDbValue -Value $Notes)
            }
        }
        catch {
            Write-Error -Message "Could not add activity '$Name': $($_.Exception.Message)" -Category WriteError -TargetObject $Name
            return
        }

        Write-PSBarLog -Message "Added activity '$Name' ($activityId) of type '$Type', $startText - $endText, $where." -Level Info
        Get-PSBarActivity -Id $activityId
    }
}
