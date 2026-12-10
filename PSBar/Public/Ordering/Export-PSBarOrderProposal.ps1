function Export-PSBarOrderProposal {
    <#
    .SYNOPSIS
        Writes an order proposal to CSV files or an Excel workbook.

    .DESCRIPTION
        Takes the PSBar.OrderLine objects of Get-PSBarOrderProposal through
        the pipeline and writes them, per supplier, to the folder in -Path.
        The folder is made when it does not exist.

        -Format Csv: one file per supplier, named
        bestelvoorstel_<supplier>_<YYYY-MM-DD>.csv, in UTF-8 with a byte
        order mark (BOM). Without the BOM, Excel reads the file in the old
        Windows code page and shows accents wrong (an e with an accent
        becomes two odd characters).
        The separator is -Delimiter, by default a semicolon. AvgPerDay is written
        with the decimal separator of the current culture, the way Excel on
        this computer expects it.

        -Format Excel (default): one workbook bestelvoorstel_<YYYY-MM-DD>.xlsx
        with one worksheet per supplier, made with the module ImportExcel
        (Excel itself is not needed). Each worksheet has the supplier and the
        date at the top, then the lines sorted by location and product, and
        at the bottom the total number of packs. The columns are sized to fit
        and the title and header rows stay in view when scrolling.

        ImportExcel is only checked here, not when PSBar is loaded: only this
        export needs it. When it is missing, an error says how to install it,
        or to use -Format Csv.

        The date in the file names is the UTC date of today. A file that
        exists already is only replaced with -Force; without -Force it gets an
        error and stays as it is, and the other files are still written.
        Supports -WhatIf and -Confirm.

        Returns a FileInfo object for every file that was written.

    .PARAMETER InputObject
        The PSBar.OrderLine objects of Get-PSBarOrderProposal.

    .PARAMETER Path
        The folder for the files. Default: ExportPath of the configuration
        (%ProgramData%\PSBar\export unless set otherwise).

    .PARAMETER Format
        'Excel' (default) or 'Csv'.

    .PARAMETER Delimiter
        The separator of the CSV files. Default: a semicolon, which Excel
        expects with Belgian (and most European) regional settings.

    .PARAMETER Force
        Replace files that exist already.

    .EXAMPLE
        Get-PSBarOrderProposal | Export-PSBarOrderProposal -Path C:\PSBar\Bestellingen

        Writes today's order proposal to one Excel workbook, one worksheet per
        supplier.

    .EXAMPLE
        Get-PSBarOrderProposal -Supplier 'Brouwerij*' | Export-PSBarOrderProposal -Path .\export -Format Csv -Force

        Writes one CSV file per brewery and replaces the files of today.

    .NOTES
        Role:     None of its own: the order lines come from Get-
                  PSBarOrderProposal, which needs Manager.
        Runs on:  The central host or a bar location (normally the central
                  host).
        Changes:  Writes files in -Path.

        The Excel format needs the module ImportExcel, for all users:
        Install-Module -Name ImportExcel -Scope AllUsers.

    .LINK
        about_PSBar
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([System.IO.FileInfo])]
    param (
        [Parameter(Mandatory = $true, ValueFromPipeline = $true)]
        [ValidateNotNull()]
        # Checked on the properties, not the type name: a line that came back
        # through remoting is a Deserialized.PSBar.OrderLine.
        [ValidateScript({
                foreach ($name in @('Supplier', 'Location', 'Product', 'OrderQuantity', 'Packs')) {
                    if ($null -eq $_.PSObject.Properties[$name]) {
                        throw "The input is not an order line (PSBar.OrderLine): it has no property '$name'. Use the output of Get-PSBarOrderProposal."
                    }
                }
                $true
            })]
        [PSObject[]]$InputObject,

        [ValidateNotNullOrEmpty()]
        [string]$Path,

        [ValidateSet('Excel', 'Csv')]
        [string]$Format = 'Excel',

        [char]$Delimiter = ';',

        [switch]$Force
    )

    begin {
        $lines = New-Object -TypeName 'System.Collections.Generic.List[object]'
    }

    process {
        foreach ($line in $InputObject) { $lines.Add($line) }
    }

    end {
        if ($lines.Count -eq 0) {
            Write-Warning 'There are no order lines, so nothing was exported.'
            return
        }

        # ImportExcel is checked before anything is written.
        if ($Format -eq 'Excel') {
            if ($null -eq (Get-Module -ListAvailable -Name ImportExcel | Select-Object -First 1)) {
                throw ('The module ImportExcel is needed for -Format Excel, but it is not installed. ' +
                       'Install it with: Install-Module -Name ImportExcel -Scope CurrentUser. ' +
                       'Or export to CSV with -Format Csv, which needs no extra module.')
            }
            try {
                Import-Module -Name ImportExcel -ErrorAction Stop
            }
            catch {
                throw "The module ImportExcel could not be loaded: $($_.Exception.Message) Or export to CSV with -Format Csv."
            }
        }

        if (-not $PSBoundParameters.ContainsKey('Path')) {
            $Path = [string](Get-PSBarConfig -ErrorAction Stop).ExportPath
        }
        $folder = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
        if (-not (Test-Path -Path $folder -PathType Container)) {
            if (-not $PSCmdlet.ShouldProcess($folder, 'Create folder')) { return }
            try {
                $null = New-Item -Path $folder -ItemType Directory -Force -Confirm:$false -ErrorAction Stop
            }
            catch {
                throw "Could not create the folder ${folder}: $($_.Exception.Message)"
            }
        }

        $date    = [DateTime]::UtcNow.ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
        # PlannedActivities (version 1.1.0) last, so the columns of 1.0.0 keep their place.
        $columns = @('Supplier', 'Location', 'Product', 'CurrentStock', 'AvgPerDay', 'TargetStock', 'PackSize', 'Packs', 'OrderQuantity', 'Reason', 'PlannedActivities')
        $groups  = @($lines | Group-Object -Property Supplier | Sort-Object -Property Name)

        # A name that is safe in a file name: no characters Windows refuses, no spaces.
        $toFileName = {
            param ($text)
            $name = [string]$text
            foreach ($character in [IO.Path]::GetInvalidFileNameChars()) { $name = $name.Replace([string]$character, '_') }
            $name = ($name -replace '\s+', '_').Trim('_')
            if ([string]::IsNullOrEmpty($name)) { $name = 'unknown' }
            $name
        }

        # Checks one target file: $true when it may be written.
        $mayWrite = {
            param ($file, $action)
            if ((Test-Path -Path $file -PathType Leaf) -and -not $Force) {
                Write-Error -Message "The file $file exists already and was not replaced. Use -Force to replace it." `
                            -Category ResourceExists -TargetObject $file
                return $false
            }
            $verb = $action
            if (Test-Path -Path $file -PathType Leaf) { $verb = "$action (replace the existing file)" }
            $PSCmdlet.ShouldProcess($file, $verb)
        }

        # The lines of one supplier, sorted by location and product, with the chosen columns.
        $selectRows = {
            param ($group)
            @($group.Group | Sort-Object -Property Location, Product | Select-Object -Property $columns)
        }

        if ($Format -eq 'Csv') {
            $utf8WithBom = New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $true
            foreach ($group in $groups) {
                $file = Join-Path -Path $folder -ChildPath ("bestelvoorstel_{0}_{1}.csv" -f (& $toFileName $group.Name), $date)
                if (-not (& $mayWrite $file 'Write the order proposal as CSV')) { continue }

                $rows = foreach ($row in (& $selectRows $group)) {
                    # The decimal separator of this computer's culture, as Excel here reads it.
                    if ($null -ne $row.AvgPerDay) {
                        $row.AvgPerDay = ([double]$row.AvgPerDay).ToString([Globalization.CultureInfo]::CurrentCulture)
                    }
                    $row
                }
                try {
                    $text = @($rows | ConvertTo-Csv -NoTypeInformation -Delimiter $Delimiter)
                    # WriteAllLines with a UTF8Encoding($true) writes the BOM on 5.1 and 7 alike.
                    [IO.File]::WriteAllLines($file, [string[]]$text, $utf8WithBom)
                }
                catch {
                    Write-Error -Message "Could not write ${file}: $($_.Exception.Message)" -TargetObject $file
                    continue
                }
                Write-PSBarLog -Message "Export-PSBarOrderProposal: wrote $(@($rows).Count) line(s) of $($group.Name) to $file." -Level Info
                New-Object -TypeName System.IO.FileInfo -ArgumentList $file
            }
            return
        }

        # --- Excel: one workbook, one worksheet per supplier ---
        $file = Join-Path -Path $folder -ChildPath "bestelvoorstel_$date.xlsx"
        if (-not (& $mayWrite $file 'Write the order proposal as an Excel workbook')) { return }
        if (Test-Path -Path $file -PathType Leaf) {
            # Export-Excel adds worksheets to an existing workbook; start from an empty one.
            try {
                Remove-Item -Path $file -Force -Confirm:$false -ErrorAction Stop
            }
            catch {
                throw "Could not replace ${file}: $($_.Exception.Message) Is it open in Excel?"
            }
        }

        $usedNames = @{}
        foreach ($group in $groups) {
            # A worksheet name: at most 31 characters, none of []:*?/\ and unique.
            $sheet = ([string]$group.Name -replace '[\[\]:\*\?/\\]', '_').Trim()
            if ([string]::IsNullOrEmpty($sheet)) { $sheet = 'Supplier' }
            if ($sheet.Length -gt 31) { $sheet = $sheet.Substring(0, 31) }
            $base = $sheet
            $number = 2
            while ($usedNames.ContainsKey($sheet)) {
                $suffix = " ($number)"
                $sheet  = $base.Substring(0, [math]::Min($base.Length, 31 - $suffix.Length)) + $suffix
                $number++
            }
            $usedNames[$sheet] = $true

            $rows = @(& $selectRows $group)
            $totalPacks = 0
            foreach ($row in $rows) { $totalPacks += [int]$row.Packs }
            # The total as the last row, under the Packs column.
            $total = [PSCustomObject]@{}
            foreach ($column in $columns) { $total | Add-Member -MemberType NoteProperty -Name $column -Value $null }
            $total.Location = 'Total packs'
            $total.Packs    = $totalPacks

            try {
                # The title is row 1 and the header row 2; FreezePane 3,1
                # keeps both in view when scrolling.
                Export-Excel -Path $file -WorksheetName $sheet -InputObject (@($rows) + @($total)) `
                             -Title "Order proposal - $($group.Name) - $date" -TitleBold `
                             -AutoSize -BoldTopRow -FreezePane 3, 1 -ErrorAction Stop
            }
            catch {
                throw "Could not write the worksheet of $($group.Name) to ${file}: $($_.Exception.Message)"
            }
            Write-PSBarLog -Message "Export-PSBarOrderProposal: wrote $($rows.Count) line(s) of $($group.Name) to worksheet '$sheet' of $file." -Level Info
        }
        New-Object -TypeName System.IO.FileInfo -ArgumentList $file
    }
}
