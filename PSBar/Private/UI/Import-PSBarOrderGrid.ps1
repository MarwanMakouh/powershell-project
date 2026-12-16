function Import-PSBarOrderGrid {
    <#
    .SYNOPSIS
        Fetches the order proposal for the tab Bestellen, in the background.

    .DESCRIPTION
        Runs Get-PSBarOrderProposal in a separate runspace with
        Invoke-PSBarUiBackground, so the window keeps responding. While it
        runs, the buttons are disabled and the status bar says so; the first
        time a grey skeleton stands in for the table (Set-PSBarUiLoading).
        Then, on the UI thread:

          - an error: shown with Show-PSBarUiError, the old lines stay
          - otherwise: the lines and the warnings are kept in the state of
            the tab, the lists Leverancier and Locatie are filled with what
            was found (Set-PSBarUiChoice), and Show-PSBarOrderGrid shows the
            table

    .PARAMETER State
        The hashtable of the tab Bestellen (see New-PSBarOrderTab).

    .EXAMPLE
        Import-PSBarOrderGrid -State $page.Tag
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [hashtable]$State
    )

    Set-PSBarUiLastAction -Form $State.Form -Text 'Bezig met het bestelvoorstel ophalen...'
    if ($null -ne $State['Loading']) { Set-PSBarUiLoading -Target $State.Loading -Loading $true -KeepData:(@($State.Lines).Count -gt 0) }
    Invoke-PSBarUiBackground -Context $State -ScriptBlock {
        $found = $null
        $lines = @(Get-PSBarOrderProposal -WarningVariable found -WarningAction SilentlyContinue -ErrorAction Stop)
        [PSCustomObject]@{ Lines = $lines; Warnings = @($found | ForEach-Object { [string]$_ }) }
    } -OnComplete {
        param ($Result, $ErrorRecord, $Context)
        if ($null -ne $Context['Loading']) { Set-PSBarUiLoading -Target $Context.Loading -Loading $false }
        if ($null -ne $ErrorRecord) {
            Show-PSBarUiError -ErrorRecord $ErrorRecord -Action 'Het bestelvoorstel ophalen' -Form $Context.Form
            return
        }
        $answer = @($Result)[0]
        $Context.Lines    = @($answer.Lines)
        $Context.Warnings = @($answer.Warnings)
        Set-PSBarUiChoice -ComboBox $Context.SupplierBox -Value @($Context.Lines | ForEach-Object { [string]$_.Supplier }) -State $Context
        Set-PSBarUiChoice -ComboBox $Context.LocationBox -Value @($Context.Lines | ForEach-Object { [string]$_.Location }) -State $Context
        Show-PSBarOrderGrid -State $Context
        Set-PSBarUiLastAction -Form $Context.Form -Text "Bestelvoorstel opgehaald ($($Context.Lines.Count) regel(s))"
    }
}
