function Send-PSBarUiOrder {
    <#
    .SYNOPSIS
        Mails the visible lines of the tab Bestellen to the person responsible, after confirmation.

    .DESCRIPTION
        What the button Mailen naar verantwoordelijke does:

          1. the visible lines (Get-PSBarUiOrderLine); none: a message
          2. a question that shows to whom the mail goes (Mail.To of the
             configuration), how many lines and which filters; No is the
             default and stops here
          3. Send-PSBarOrderProposal, without -ToSupplier: one mail to the
             person responsible, who checks it before anything is ordered.
             The dashboard never mails a supplier directly
          4. a confirmation, and the mail in the status bar

        An error is shown with Show-PSBarUiError.

    .PARAMETER State
        The hashtable of the tab Bestellen (see New-PSBarOrderTab).

    .EXAMPLE
        Send-PSBarUiOrder -State $page.Tag
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [hashtable]$State
    )

    $lines = @(Get-PSBarUiOrderLine -State $State)
    if ($lines.Count -eq 0) {
        Show-PSBarUiMessage -Icon Information -Owner $State.Form -Text 'Er zijn geen regels om te mailen. Klik eerst op Vernieuwen, of kies Alle.'
        return
    }

    try {
        $to = [string](Get-PSBarConfig -ErrorAction Stop).Mail.To
    }
    catch {
        Show-PSBarUiError -ErrorRecord $_ -Action 'De configuratie van de mail lezen' -Form $State.Form
        return
    }
    if ([string]::IsNullOrWhiteSpace($to)) {
        Show-PSBarUiMessage -Icon Warning -Owner $State.Form -Text 'Er is geen ontvanger ingesteld (Mail.To in de configuratie). Vraag een beheerder om die in te vullen.'
        return
    }

    $newLine = [Environment]::NewLine
    $question = "Het bestelvoorstel wordt gemaild naar:$newLine$newLine    $to$newLine$newLine" +
                "Regels: $($lines.Count) (leverancier: $([string]$State.SupplierBox.SelectedItem), locatie: $([string]$State.LocationBox.SelectedItem))$newLine$newLine" +
                'De mail gaat naar de verantwoordelijke, niet naar de leveranciers. Doorgaan?'
    if (-not (Show-PSBarUiQuestion -Text $question -Title 'Bestelvoorstel mailen' -Owner $State.Form)) { return }

    $State.Form.UseWaitCursor = $true
    try {
        $null = $lines | Send-PSBarOrderProposal -Confirm:$false -ErrorAction Stop
    }
    catch {
        $State.Form.UseWaitCursor = $false
        Show-PSBarUiError -ErrorRecord $_ -Action 'Het bestelvoorstel mailen' -Form $State.Form
        return
    }
    $State.Form.UseWaitCursor = $false
    Set-PSBarUiLastAction -Form $State.Form -Text "Bestelvoorstel gemaild naar $to"
    Show-PSBarUiMessage -Icon Information -Owner $State.Form -Text "Het bestelvoorstel ($($lines.Count) regel(s)) is gemaild naar $to."
}
