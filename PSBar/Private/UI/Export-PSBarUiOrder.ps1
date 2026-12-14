function Export-PSBarUiOrder {
    <#
    .SYNOPSIS
        Exports the visible lines of the tab Bestellen to Excel, in a folder the user chooses.

    .DESCRIPTION
        What the button Exporteren naar Excel does:

          1. the visible lines (Get-PSBarUiOrderLine); none: a message
          2. a folder, chosen with a FolderBrowserDialog
             (Select-PSBarUiFolder), starting at ExportPath of the
             configuration; cancel stops here
          3. Export-PSBarOrderProposal -Format Excel -Force: one workbook
             with one worksheet per supplier. -Force replaces the workbook of
             today in that folder: choosing the export again means a newer
             version
          4. the folder opens in File Explorer (Invoke-Item), and the status
             bar shows the export

        An error (for example the module ImportExcel is missing) is shown
        with Show-PSBarUiError.

    .PARAMETER State
        The hashtable of the tab Bestellen (see New-PSBarOrderTab).

    .EXAMPLE
        Export-PSBarUiOrder -State $page.Tag
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [hashtable]$State
    )

    $lines = @(Get-PSBarUiOrderLine -State $State)
    if ($lines.Count -eq 0) {
        Show-PSBarUiMessage -Icon Information -Owner $State.Form -Text 'Er zijn geen regels om te exporteren. Klik eerst op Vernieuwen, of kies Alle.'
        return
    }

    $start = ''
    try { $start = [string](Get-PSBarConfig -ErrorAction Stop).ExportPath } catch { $start = '' }
    $folder = Select-PSBarUiFolder -Description 'Kies de map voor het Excel-bestand met het bestelvoorstel.' -SelectedPath $start -Owner $State.Form
    if ([string]::IsNullOrWhiteSpace($folder)) { return }

    $State.Form.UseWaitCursor = $true
    try {
        $files = @($lines | Export-PSBarOrderProposal -Path $folder -Format Excel -Force -Confirm:$false -ErrorAction Stop)
        $State.Form.UseWaitCursor = $false
        Invoke-Item -LiteralPath $folder -ErrorAction Stop
    }
    catch {
        $State.Form.UseWaitCursor = $false
        Show-PSBarUiError -ErrorRecord $_ -Action 'Het bestelvoorstel exporteren' -Form $State.Form
        return
    }
    Set-PSBarUiLastAction -Form $State.Form -Text "Bestelvoorstel geexporteerd naar $folder ($($files.Count) bestand(en))"
}
