function Select-PSBarUiFolder {
    <#
    .SYNOPSIS
        Asks for a folder with a FolderBrowserDialog.

    .DESCRIPTION
        A thin wrapper around System.Windows.Forms.FolderBrowserDialog, so the
        tab Bestellen (and its tests, with a mock) does not open the dialog
        directly. The dialog may make a new folder.

        Returns the chosen folder, or nothing when the user cancels.

    .PARAMETER Description
        The text above the folders.

    .PARAMETER SelectedPath
        The folder that is selected at the start. Optional.

    .PARAMETER Owner
        The dashboard window. Optional.

    .EXAMPLE
        $folder = Select-PSBarUiFolder -Description 'Waar komt het Excel-bestand?' -SelectedPath C:\ProgramData\PSBar\export
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Description,

        [string]$SelectedPath,

        [object]$Owner
    )

    $dialog = New-Object -TypeName System.Windows.Forms.FolderBrowserDialog
    try {
        $dialog.Description         = $Description
        $dialog.ShowNewFolderButton = $true
        if ((-not [string]::IsNullOrWhiteSpace($SelectedPath)) -and (Test-Path -LiteralPath $SelectedPath -PathType Container)) {
            $dialog.SelectedPath = $SelectedPath
        }
        if ($null -ne $Owner) { $answer = $dialog.ShowDialog($Owner) } else { $answer = $dialog.ShowDialog() }
        if ($answer -eq [System.Windows.Forms.DialogResult]::OK) { $dialog.SelectedPath }
    }
    finally {
        $dialog.Dispose()
    }
}
