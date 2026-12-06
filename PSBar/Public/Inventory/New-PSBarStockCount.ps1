function New-PSBarStockCount {
    <#
    .SYNOPSIS
        Saves a stock count on this endpoint.

    .DESCRIPTION
        A stock count is one StockCount row with one line per counted
        product. It can be entered in two ways:

        a. From the pipeline, for example from a CSV file:
             Import-Csv .\telling.csv | New-PSBarStockCount
           Every input object needs Quantity and ProductName or ProductId.
           All lines are collected first and saved together as ONE count.

        b. Interactively, with -Interactive. For every active product the
           bar employee is asked for the quantity; the question shows the
           product and the quantity of the previous count. Enter without a
           value skips the product.

        Checks: the product exists and is active, the quantity is a whole
        number of 0 or more, and no product appears twice in the same count.
        When any line is wrong, nothing is saved and one error lists every
        problem with its line number.

        The count and all its lines are saved in one transaction.
        CountedUtc is the current time in UTC, or the time in -CountedUtc;
        CountedBy is the current user, and SyncedUtc stays empty until the
        central host has pulled the count.

        -CountedUtc is for counts made earlier, for example the paper counts
        of the weeks before PSBar was used. A local time (for example from
        Get-Date) is converted to UTC; a time without a time zone is taken as
        UTC, like the name of the parameter says (the same as -DeliveredUtc
        of Add-PSBarDelivery). A time in the future is refused, with 5 minutes
        of margin for clocks that differ slightly.

        Only on an endpoint, and only for the role Teller.

    .PARAMETER ProductName
        Name of the counted product (pipeline input). Case-insensitive.

    .PARAMETER ProductId
        Id (GUID) of the counted product (pipeline input). Used instead of
        ProductName when both are given.

    .PARAMETER Quantity
        Counted number of units (pipeline input): a whole number of 0 or more.

    .PARAMETER Interactive
        Ask the quantity of every active product on the screen.

    .PARAMETER CountedUtc
        When the count was made. Default: now. Not in the future.

    .EXAMPLE
        Import-Csv .\telling.csv | New-PSBarStockCount

        Saves the lines of telling.csv (columns ProductName and Quantity) as
        one stock count.

    .EXAMPLE
        New-PSBarStockCount -Interactive

        Asks the quantity of every active product, then saves the count.

    .EXAMPLE
        Import-Csv .\telling-2026-11-20.csv | New-PSBarStockCount -CountedUtc '2026-11-20 21:00'

        Saves a paper count of 20 November, 21:00 UTC, afterwards.

    .NOTES
        Role:     Teller.
        Runs on:  A bar location.
        Changes:  Adds a StockCount row and its lines to the local
                  database.

        A count is the new starting point of the stock: deliveries at or
        before CountedUtc are taken to be in it (see Get-PSBarStock).

    .LINK
        about_PSBar
    #>
    [CmdletBinding(SupportsShouldProcess = $true, DefaultParameterSetName = 'Pipeline')]
    [OutputType('PSBar.StockCount')]
    param (
        [Parameter(ParameterSetName = 'Pipeline', ValueFromPipelineByPropertyName = $true)]
        [AllowEmptyString()]
        [string]$ProductName,

        [Parameter(ParameterSetName = 'Pipeline', ValueFromPipelineByPropertyName = $true)]
        [AllowEmptyString()]
        [string]$ProductId,

        # [object]: a CSV gives text; the check below turns it into a whole
        # number and reports a clear error per line when it is not one.
        [Parameter(ParameterSetName = 'Pipeline', ValueFromPipelineByPropertyName = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [object]$Quantity,

        [Parameter(ParameterSetName = 'Interactive', Mandatory = $true)]
        [switch]$Interactive,

        # In every parameter set. Checked in begin, for a clear message.
        [datetime]$CountedUtc
    )

    begin {
        Assert-PSBarHostRole -HostRole Endpoint -Reason 'A stock count is entered at the bar location.'
        Assert-PSBarPermission -Role Teller

        # --- When: now, or -CountedUtc in UTC and not in the future ---
        $countedAt = [DateTime]::UtcNow
        if ($PSBoundParameters.ContainsKey('CountedUtc')) {
            if ($CountedUtc.Kind -eq [DateTimeKind]::Local) {
                $countedAt = $CountedUtc.ToUniversalTime()
            }
            else {
                $countedAt = [DateTime]::SpecifyKind($CountedUtc, [DateTimeKind]::Utc)
            }
            if ($countedAt -gt [DateTime]::UtcNow.AddMinutes(5)) {
                throw "CountedUtc $($countedAt.ToString('u')) is in the future. A stock count can only be entered for now or for a moment in the past."
            }
        }

        $config     = Get-PSBarConfig -ErrorAction Stop
        $locationId = [string]$config.LocationId

        # All products once, indexed by Id and by name (hashtable keys are
        # case-insensitive, so 'leffe blond' finds 'Leffe Blond').
        $allProducts   = @(Get-PSBarProduct -IncludeInactive)
        $productById   = @{}
        $productByName = @{}
        foreach ($product in $allProducts) {
            $productById[$product.Id]     = $product
            $productByName[$product.Name] = $product
        }

        $lines       = New-Object -TypeName 'System.Collections.Generic.List[object]'
        $problems    = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $lineOfId    = @{}   # ProductId -> line number, to find duplicates
        $lineNumber  = 0
    }

    process {
        if ($PSCmdlet.ParameterSetName -ne 'Pipeline') {
            return
        }
        # Called without pipeline input and without parameters: nothing to do.
        if (-not ($PSBoundParameters.ContainsKey('ProductName') -or $PSBoundParameters.ContainsKey('ProductId') -or
                  $PSBoundParameters.ContainsKey('Quantity'))) {
            return
        }

        $lineNumber++

        # --- Product ---
        $product = $null
        if (-not [string]::IsNullOrWhiteSpace($ProductId)) {
            $product = $productById[$ProductId.Trim().ToLowerInvariant()]
            if ($null -eq $product) {
                $problems.Add("Line ${lineNumber}: no product with Id '$ProductId'.")
            }
        }
        elseif (-not [string]::IsNullOrWhiteSpace($ProductName)) {
            $product = $productByName[$ProductName.Trim()]
            if ($null -eq $product) {
                $problems.Add("Line ${lineNumber}: no product named '$ProductName'.")
            }
        }
        else {
            $problems.Add("Line ${lineNumber}: no ProductName or ProductId.")
        }
        if (($null -ne $product) -and -not $product.Active) {
            $problems.Add("Line ${lineNumber}: product '$($product.Name)' is inactive and cannot be counted.")
            $product = $null
        }

        # --- Quantity ---
        $count = 0
        $quantityText = ([string]$Quantity).Trim()
        if (-not [int]::TryParse($quantityText, [ref]$count) -or ($count -lt 0)) {
            $problems.Add("Line ${lineNumber}: quantity '$quantityText' is not a whole number of 0 or more.")
            return
        }

        # --- Duplicate ---
        if ($null -eq $product) {
            return
        }
        if ($lineOfId.ContainsKey($product.Id)) {
            $problems.Add("Line ${lineNumber}: product '$($product.Name)' was already counted on line $($lineOfId[$product.Id]).")
            return
        }
        $lineOfId[$product.Id] = $lineNumber
        $lines.Add([PSCustomObject]@{ ProductId = $product.Id; ProductName = $product.Name; Quantity = $count })
    }

    end {
        # --- Interactive: ask every active product ---
        if ($Interactive) {
            $previousQuery = @'
SELECT l.ProductId, l.Quantity
FROM StockCountLine l
JOIN StockCount c ON c.Id = l.CountId
WHERE c.LocationId = @LocationId
  AND c.CountedUtc = (
      SELECT MAX(c2.CountedUtc)
      FROM StockCount c2
      JOIN StockCountLine l2 ON l2.CountId = c2.Id
      WHERE c2.LocationId = @LocationId AND l2.ProductId = l.ProductId);
'@
            $previous = @{}
            foreach ($row in @(Invoke-PSBarQuery -Query $previousQuery -SqlParameters @{ LocationId = $locationId })) {
                $previous[[string]$row.ProductId] = [int]$row.Quantity
            }

            $activeProducts = @($allProducts | Where-Object { $_.Active } | Sort-Object -Property Category, Name)
            $position = 0
            foreach ($product in $activeProducts) {
                $position++
                $previousText = 'not counted before'
                if ($previous.ContainsKey($product.Id)) {
                    $previousText = "previous count: $($previous[$product.Id])"
                }
                $prompt = "[$position/$($activeProducts.Count)] $($product.Name) ($($product.Category), $previousText) - quantity, or Enter to skip"

                while ($true) {
                    $answer = (Read-Host -Prompt $prompt).Trim()
                    if ($answer.Length -eq 0) {
                        break
                    }
                    $count = 0
                    if ([int]::TryParse($answer, [ref]$count) -and ($count -ge 0)) {
                        $lines.Add([PSCustomObject]@{ ProductId = $product.Id; ProductName = $product.Name; Quantity = $count })
                        break
                    }
                    Write-Warning "'$answer' is not a whole number of 0 or more. Try again, or press Enter to skip."
                }
            }
        }

        # --- Check ---
        if ($problems.Count -gt 0) {
            throw ("The stock count was not saved. Fix these line(s) and try again:`n - " + ($problems -join "`n - "))
        }
        if ($lines.Count -eq 0) {
            Write-Warning 'No lines were entered, so no stock count was saved.'
            return
        }

        $target = "$($lines.Count) line(s) for location '$($config.LocationName)'"
        if (-not $PSCmdlet.ShouldProcess($target, 'Save stock count')) {
            return
        }

        # --- Save: count and lines in one transaction ---
        $countId    = [guid]::NewGuid().ToString()
        $countedText = $countedAt.ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture)
        $countedBy   = '{0}\{1}' -f [Environment]::UserDomainName, [Environment]::UserName

        Invoke-PSBarTransaction -ScriptBlock {
            param ($connection)
            $null = Invoke-PSBarQuery -SQLiteConnection $connection -As NonQuery `
                -Query 'INSERT INTO StockCount (Id, LocationId, CountedUtc, CountedBy, SyncedUtc) VALUES (@Id, @LocationId, @CountedUtc, @CountedBy, NULL);' `
                -SqlParameters @{ Id = $countId; LocationId = $locationId; CountedUtc = $countedText; CountedBy = $countedBy }
            foreach ($line in $lines) {
                $null = Invoke-PSBarQuery -SQLiteConnection $connection -As NonQuery `
                    -Query 'INSERT INTO StockCountLine (CountId, ProductId, Quantity) VALUES (@CountId, @ProductId, @Quantity);' `
                    -SqlParameters @{ CountId = $countId; ProductId = $line.ProductId; Quantity = $line.Quantity }
            }
        }

        Write-PSBarLog -Message "Saved stock count $countId with $($lines.Count) line(s) by $countedBy." -Level Info

        [PSCustomObject]@{
            PSTypeName = 'PSBar.StockCount'
            Id         = $countId
            Location   = [string]$config.LocationName
            LocationId = $locationId
            CountedUtc = $countedText
            CountedBy  = $countedBy
            SyncedUtc  = $null
            LineCount  = $lines.Count
        }
    }
}
