function Import-PSBarCentralCsv {
    <#
    .SYNOPSIS
        Loads suppliers or products from a CSV file into the central database.

    .DESCRIPTION
        Helper of Initialize-PSBarCentral. Reads the CSV file, checks that the
        required columns are present, skips the rows whose name already exists
        in the database (case-insensitive, so a second run adds nothing) and
        sends the remaining rows over the pipeline to New-PSBarSupplier or
        New-PSBarProduct. Those cmdlets do the validation, the permission check
        and the logging.

        Returns the number of rows that were added.

    .PARAMETER Path
        The CSV file.

    .PARAMETER Kind
        Supplier or Product.

    .PARAMETER RequiredColumns
        Columns that must be present in the CSV file.

    .EXAMPLE
        Import-PSBarCentralCsv -Path .\suppliers.csv -Kind Supplier -RequiredColumns Name

        Adds the suppliers from suppliers.csv that do not exist yet.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateScript({ Test-Path -Path $_ -PathType Leaf })]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [ValidateSet('Supplier', 'Product')]
        [string]$Kind,

        [ValidateNotNullOrEmpty()]
        [string[]]$RequiredColumns = @('Name')
    )

    try {
        $rows = @(Import-Csv -Path $Path -ErrorAction Stop)
    }
    catch {
        throw "Could not read the $($Kind.ToLower()) file '$Path': $($_.Exception.Message)"
    }
    if ($rows.Count -eq 0) {
        Write-Warning "The $($Kind.ToLower()) file '$Path' contains no rows."
        return 0
    }

    $columns = @($rows[0].PSObject.Properties | ForEach-Object { $_.Name })
    $missing = @($RequiredColumns | Where-Object { $columns -notcontains $_ })
    if ($missing.Count -gt 0) {
        throw "The $($Kind.ToLower()) file '$Path' misses the column(s) $($missing -join ', '). Found: $($columns -join ', ')."
    }

    # Fixed query text per kind: the table name is never taken from input.
    if ($Kind -eq 'Supplier') {
        $nameQuery = 'SELECT Name FROM Supplier;'
    }
    else {
        $nameQuery = 'SELECT Name FROM Product;'
    }
    $existingNames = New-Object -TypeName 'System.Collections.Generic.HashSet[string]' -ArgumentList ([StringComparer]::OrdinalIgnoreCase)
    foreach ($row in @(Invoke-PSBarQuery -Query $nameQuery -As Rows -ErrorAction Stop)) {
        $null = $existingNames.Add([string]$row.Name)
    }

    $newRows = @($rows | Where-Object { -not $existingNames.Contains(([string]$_.Name).Trim()) })
    $skipped = $rows.Count - $newRows.Count
    if ($skipped -gt 0) {
        Write-Verbose "Skipped $skipped $($Kind.ToLower())(s) from '$Path' that already exist."
    }
    if ($newRows.Count -eq 0) {
        return 0
    }

    try {
        if ($Kind -eq 'Supplier') {
            $created = @($newRows | New-PSBarSupplier -ErrorAction Stop)
        }
        else {
            $created = @($newRows | New-PSBarProduct -ErrorAction Stop)
        }
    }
    catch {
        # The rows before the failing one are already added; a next run skips them.
        throw "Loading $($Kind.ToLower())s from '$Path' stopped: $($_.Exception.Message) Fix the file and run again; rows that were added are skipped then."
    }

    Write-Verbose "Added $($created.Count) $($Kind.ToLower())(s) from '$Path'."
    return $created.Count
}
