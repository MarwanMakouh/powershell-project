function Get-PSBarStockCount {
    <#
    .SYNOPSIS
        Returns stock counts, newest first.

    .DESCRIPTION
        On an endpoint: the counts of this location.
        On the central host: the counts of every location (as pulled by the
        synchronization), or of the locations matching -Location.

        Returns PSBar.StockCount objects with the number of lines. With
        -IncludeLines every count also gets a Lines property with the
        product, category and quantity of each line.

        -From and -To are compared with CountedUtc. A date without a time
        means midnight local time; it is converted to UTC.

        Needs the role Teller.

    .PARAMETER Last
        Return only the newest N counts (1 to 1000).

    .PARAMETER From
        Only counts made at or after this moment.

    .PARAMETER To
        Only counts made at or before this moment.

    .PARAMETER IncludeLines
        Add the lines of every count.

    .PARAMETER Location
        Central host only: name of a location, wildcards allowed.

    .EXAMPLE
        Get-PSBarStockCount -Last 1 -IncludeLines

        Returns the latest count of this endpoint with all its lines.

    .EXAMPLE
        Get-PSBarStockCount -Location 'Cafetaria' -From (Get-Date).AddDays(-7)

        On the central host: the counts of the cafetaria of the last 7 days.

    .NOTES
        Role:     Teller.
        Runs on:  The central host or a bar location.
        Changes:  Nothing, it only reads.

    .LINK
        about_PSBar
    #>
    [CmdletBinding()]
    [OutputType('PSBar.StockCount')]
    param (
        [ValidateRange(1, 1000)]
        [int]$Last,

        [datetime]$From,

        [datetime]$To,

        [switch]$IncludeLines,

        [ValidateNotNullOrEmpty()]
        [SupportsWildcards()]
        [string]$Location
    )

    Assert-PSBarPermission -Role Teller
    $config = Get-PSBarConfig -ErrorAction Stop

    if ($PSBoundParameters.ContainsKey('Location') -and ($config.HostRole -ne 'Central')) {
        throw '-Location can only be used on the central host. An endpoint only has its own stock counts.'
    }

    $invariant = [Globalization.CultureInfo]::InvariantCulture
    $query = @'
SELECT c.Id, c.LocationId, l.Name AS LocationName, c.CountedUtc, c.CountedBy, c.SyncedUtc,
       (SELECT COUNT(*) FROM StockCountLine x WHERE x.CountId = c.Id) AS LineCount
FROM StockCount c
LEFT JOIN Location l ON l.Id = c.LocationId
WHERE 1 = 1
'@
    # Every condition is fixed text; every value is a parameter.
    $parameters = @{}
    if ($config.HostRole -eq 'Endpoint') {
        $query += ' AND c.LocationId = @LocationId'
        $parameters.LocationId = [string]$config.LocationId
    }
    if ($PSBoundParameters.ContainsKey('From')) {
        $query += ' AND c.CountedUtc >= @From'
        $parameters.From = $From.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', $invariant)
    }
    if ($PSBoundParameters.ContainsKey('To')) {
        $query += ' AND c.CountedUtc <= @To'
        $parameters.To = $To.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', $invariant)
    }
    $query += ' ORDER BY c.CountedUtc DESC;'

    $counts = @(Invoke-PSBarQuery -Query $query -SqlParameters $parameters)

    if ($PSBoundParameters.ContainsKey('Location')) {
        $counts = @($counts | Where-Object { $_.LocationName -like $Location })
    }
    if ($PSBoundParameters.ContainsKey('Last')) {
        $counts = @($counts | Select-Object -First $Last)
    }

    foreach ($count in $counts) {
        $result = [PSCustomObject]@{
            PSTypeName = 'PSBar.StockCount'
            Id         = [string]$count.Id
            Location   = $count.LocationName
            LocationId = [string]$count.LocationId
            CountedUtc = [string]$count.CountedUtc
            CountedBy  = [string]$count.CountedBy
            SyncedUtc  = $count.SyncedUtc
            LineCount  = [int]$count.LineCount
        }

        if ($IncludeLines) {
            $lineRows = @(Invoke-PSBarQuery -SqlParameters @{ CountId = [string]$count.Id } -Query @'
SELECT l.ProductId, p.Name AS ProductName, p.Category, l.Quantity
FROM StockCountLine l
LEFT JOIN Product p ON p.Id = l.ProductId
WHERE l.CountId = @CountId
ORDER BY p.Category, p.Name;
'@)
            $lineObjects = @(foreach ($line in $lineRows) {
                    [PSCustomObject]@{
                        PSTypeName  = 'PSBar.StockCountLine'
                        ProductId   = [string]$line.ProductId
                        ProductName = $line.ProductName
                        Category    = $line.Category
                        Quantity    = [int]$line.Quantity
                    }
                })
            $result | Add-Member -MemberType NoteProperty -Name Lines -Value $lineObjects
        }

        $result
    }
}
