#Requires -Version 5.1
<#
.SYNOPSIS
    Compares an Excel export with ImportExcel and with Excel through COM:
    is Office needed, how long does it take, and do Excel processes stay
    behind?

.DESCRIPTION
    Writes the same table (-RowCount order lines, 8 columns) to an .xlsx file
    in three ways:

      ImportExcel              Export-Excel from the module ImportExcel. It
                               writes the file itself (EPPlus); Excel is not
                               needed. Recorded as not installed when the
                               module is missing.
      Com / QuitOnly           Excel.Application through COM: one 2D array in
                               one Range, SaveAs, then only $excel.Quit().
      Com / QuitAndRelease     the same, but every COM object is released
                               with [Runtime.InteropServices.Marshal]::ReleaseComObject
                               and the garbage collector runs, the cleanup
                               that COM needs.

    When Excel is not installed, New-Object -ComObject Excel.Application
    fails: that is recorded as "Office needed and not present".

    Excel processes (EXCEL.EXE) are counted before the run and 5 seconds
    after each COM variant. A process that is new and still there is a
    leftover. Processes that were already running are never touched; with
    -StopLeftoverExcel the leftovers of this script are stopped at the end.

.PARAMETER RowCount
    Number of rows. Default: 1000.

.PARAMETER StopLeftoverExcel
    Stop the Excel processes that this script left behind (only those that
    did not exist when the script started).

.EXAMPLE
    .\experiments\Compare-ExcelExport.ps1

    Exports 1000 rows in the three ways and reports leftover Excel processes.

.EXAMPLE
    .\experiments\Compare-ExcelExport.ps1 -RowCount 10000 -StopLeftoverExcel

    A bigger table, and stops the leftover Excel processes afterwards.
#>
[CmdletBinding()]
param (
    [ValidateRange(1, 1000000)]
    [int]$RowCount = 1000,

    [switch]$StopLeftoverExcel
)

$ErrorActionPreference = 'Stop'

function Get-ExperimentEnvironment {
    [CmdletBinding()]
    param ()
    [ordered]@{
        RunUtc         = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
        PSVersion      = $PSVersionTable.PSVersion.ToString()
        PSEdition      = [string]$PSVersionTable.PSEdition
        OS             = [Environment]::OSVersion.VersionString
        Clr            = [Environment]::Version.ToString()
        Is64BitProcess = [Environment]::Is64BitProcess
    }
}

function Save-ExperimentResult {
    [CmdletBinding()]
    param ([string]$Name, $Data)
    $folder = Join-Path -Path $PSScriptRoot -ChildPath 'results'
    $null = New-Item -Path $folder -ItemType Directory -Force
    $stamp = [DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss')
    $file  = Join-Path -Path $folder -ChildPath ('{0}-{1}-{2}.json' -f $Name, $PSVersionTable.PSEdition, $stamp)
    $Data | ConvertTo-Json -Depth 8 | Set-Content -Path $file -Encoding UTF8
    $file
}

function Get-ExcelProcessId {
    [CmdletBinding()]
    param ()
    @(Get-Process -Name EXCEL -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
}

# Releases a COM object; ignores $null and objects that are gone already.
function Clear-ComObject {
    [CmdletBinding()]
    param ($ComObject)
    if ($null -eq $ComObject) { return }
    try { $null = [Runtime.InteropServices.Marshal]::ReleaseComObject($ComObject) } catch { Write-Verbose $_.Exception.Message }
}

# --- Test data ----------------------------------------------------------------------------
$suppliers = @('Brouwerij Het Anker', 'Drankcentrale', 'Wijnhandel Rose')
$rows = for ($i = 1; $i -le $RowCount; $i++) {
    [PSCustomObject]@{
        Supplier      = $suppliers[$i % 3]
        Location      = @('Cafetaria', 'Afdelingsbar')[$i % 2]
        Product       = "Product $i"
        CurrentStock  = $i % 50
        AvgPerDay     = [math]::Round(($i % 17) / 3, 2)
        PackSize      = 24
        Packs         = $i % 5
        OrderQuantity = ($i % 5) * 24
    }
}
$columns = @('Supplier', 'Location', 'Product', 'CurrentStock', 'AvgPerDay', 'PackSize', 'Packs', 'OrderQuantity')

$workFolder = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath ('psbar-exp-' + [guid]::NewGuid().ToString('N'))
$null = New-Item -Path $workFolder -ItemType Directory -Force
$excelAtStart = Get-ExcelProcessId
$results = New-Object -TypeName 'System.Collections.Generic.List[object]'

# --- ImportExcel --------------------------------------------------------------------------
$row = [ordered]@{
    Method = 'ImportExcel'; Variant = 'Export-Excel'; OfficeNeeded = $false; Available = $false; Works = $false
    DurationMs = $null; FileBytes = $null; LeftoverExcelProcesses = $null; Version = $null; Error = $null
}
$module = Get-Module -Name ImportExcel -ListAvailable | Sort-Object -Property Version -Descending | Select-Object -First 1
if ($null -eq $module) {
    $row.Error = 'ImportExcel is not installed: Install-Module -Name ImportExcel -Scope CurrentUser'
}
else {
    $row.Available = $true
    $row.Version   = $module.Version.ToString()
    try {
        Import-Module -Name $module.Path -Force
        $file  = Join-Path -Path $workFolder -ChildPath 'importexcel.xlsx'
        $clock = [Diagnostics.Stopwatch]::StartNew()
        $rows | Export-Excel -Path $file -WorksheetName 'Bestelvoorstel' -AutoSize -BoldTopRow -FreezeTopRow
        $clock.Stop()
        $row.DurationMs = [math]::Round($clock.Elapsed.TotalMilliseconds)
        $row.FileBytes  = (Get-Item -Path $file).Length
        $row.Works      = $true
        $row.LeftoverExcelProcesses = @(Get-ExcelProcessId | Where-Object { $excelAtStart -notcontains $_ }).Count
    }
    catch {
        $row.Error = $_.Exception.Message
    }
}
$results.Add($row)

# --- Excel through COM --------------------------------------------------------------------
foreach ($variant in 'QuitOnly', 'QuitAndRelease') {
    $row = [ordered]@{
        Method = 'Excel COM'; Variant = $variant; OfficeNeeded = $true; Available = $false; Works = $false
        DurationMs = $null; FileBytes = $null; LeftoverExcelProcesses = $null; LeftoverProcessIds = @(); Version = $null; Error = $null
    }
    $before = Get-ExcelProcessId
    $excel = $null; $workbooks = $null; $workbook = $null; $sheet = $null; $range = $null
    try {
        try {
            $excel = New-Object -ComObject Excel.Application
        }
        catch {
            throw "Office needed and not present: Excel.Application cannot be created ($($_.Exception.Message))."
        }
        $row.Available = $true
        $row.Version   = [string]$excel.Version
        $excel.Visible = $false
        $excel.DisplayAlerts = $false

        $file  = Join-Path -Path $workFolder -ChildPath "com-$variant.xlsx"
        $clock = [Diagnostics.Stopwatch]::StartNew()
        $workbooks = $excel.Workbooks
        $workbook  = $workbooks.Add()
        $sheet     = $workbook.Worksheets.Item(1)
        $sheet.Name = 'Bestelvoorstel'

        # One 2D array in one Range: one call to Excel instead of one per cell.
        $values = New-Object -TypeName 'object[,]' -ArgumentList ($RowCount + 1), $columns.Count
        for ($c = 0; $c -lt $columns.Count; $c++) { $values[0, $c] = $columns[$c] }
        for ($r = 0; $r -lt $RowCount; $r++) {
            for ($c = 0; $c -lt $columns.Count; $c++) { $values[($r + 1), $c] = $rows[$r].($columns[$c]) }
        }
        $range = $sheet.Range($sheet.Cells.Item(1, 1), $sheet.Cells.Item($RowCount + 1, $columns.Count))
        $range.Value2 = $values
        $null = $range.Columns.AutoFit()
        # 51 = xlOpenXMLWorkbook (.xlsx)
        $workbook.SaveAs($file, 51)
        $workbook.Close($false)
        $clock.Stop()
        $row.DurationMs = [math]::Round($clock.Elapsed.TotalMilliseconds)
        $row.FileBytes  = (Get-Item -Path $file).Length
        $row.Works      = $true
    }
    catch {
        $row.Error = $_.Exception.Message
    }
    finally {
        if ($null -ne $excel) {
            try { $excel.Quit() } catch { Write-Verbose $_.Exception.Message }
            if ($variant -eq 'QuitAndRelease') {
                foreach ($comObject in @($range, $sheet, $workbook, $workbooks, $excel)) { Clear-ComObject -ComObject $comObject }
                $range = $null; $sheet = $null; $workbook = $null; $workbooks = $null; $excel = $null
                [GC]::Collect()
                [GC]::WaitForPendingFinalizers()
            }
        }
    }

    if ($row.Available) {
        Start-Sleep -Seconds 5
        $leftover = @(Get-ExcelProcessId | Where-Object { ($before -notcontains $_) })
        $row.LeftoverExcelProcesses = $leftover.Count
        $row.LeftoverProcessIds     = $leftover
    }
    $results.Add($row)
}

# --- Clean up -----------------------------------------------------------------------------
$leftAtEnd = @(Get-ExcelProcessId | Where-Object { $excelAtStart -notcontains $_ })
$stopped = @()
if ($StopLeftoverExcel -and ($leftAtEnd.Count -gt 0)) {
    foreach ($id in $leftAtEnd) {
        Stop-Process -Id $id -Force -ErrorAction SilentlyContinue
        $stopped += $id
    }
}

$data = [ordered]@{
    Experiment                = 'Compare-ExcelExport'
    Environment               = Get-ExperimentEnvironment
    Parameters                = [ordered]@{ RowCount = $RowCount; Columns = $columns.Count }
    Results                   = $results.ToArray()
    LeftoverExcelAtEnd        = $leftAtEnd
    StoppedLeftoverExcel      = $stopped
}
$file = Save-ExperimentResult -Name 'Compare-ExcelExport' -Data $data
Remove-Item -Path $workFolder -Recurse -Force -ErrorAction SilentlyContinue

$results | ForEach-Object { [PSCustomObject]$_ } | Format-Table Method, Variant, OfficeNeeded, Available, Works, DurationMs, LeftoverExcelProcesses -AutoSize
"Results: $file"
