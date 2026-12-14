function Repair-PSBarUiEndpoint {
    <#
    .SYNOPSIS
        Repairs the drift shown in the drift window, after confirmation, in the background.

    .DESCRIPTION
        What the button Herstellen of Show-PSBarDriftDialog does:

          1. a question with the hosts that will be repaired; a repair can run
             Install-PSBar and take minutes. No (the default) stops here
          2. Repair-PSBarEndpoint -ComputerName <those hosts> in a separate
             runspace (Invoke-PSBarUiBackground), with the button disabled
             and the wait cursor on the drift window
          3. afterwards a summary per drift (Repaired, NotRepaired, Failed or
             Unreachable), the last action in the status bar of the
             dashboard, and the drift window closes

    .PARAMETER Context
        The hashtable in the Tag of the button Herstellen: Dialog, Owner,
        Hosts and Button.

    .EXAMPLE
        Repair-PSBarUiEndpoint -Context $button.Tag
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [hashtable]$Context
    )

    $hosts = @($Context.Hosts)
    if ($hosts.Count -eq 0) { return }
    $question = "Drift herstellen op $($hosts -join ', ')?$([Environment]::NewLine)$([Environment]::NewLine)" +
                'Repair-PSBarEndpoint zet elke afwijking terug, zo nodig met Install-PSBar. Dat kan enkele minuten duren.'
    if (-not (Show-PSBarUiQuestion -Text $question -Title 'Drift herstellen' -Owner $Context.Dialog)) { return }

    Set-PSBarUiLastAction -Form $Context.Owner -Text "Bezig met herstellen ($($hosts -join ', '))..."
    Invoke-PSBarUiBackground -Control $Context.Button -Form $Context.Dialog -Context $Context -ArgumentList (, $hosts) -ScriptBlock {
        param ($computerName)
        Repair-PSBarEndpoint -ComputerName $computerName -Confirm:$false -WarningAction SilentlyContinue
    } -OnComplete {
        param ($Result, $ErrorRecord, $Repair)
        $results = @($Result | Where-Object { ($null -ne $_) -and ($null -ne $_.PSObject.Properties['HostName']) })
        if (($results.Count -eq 0) -and ($null -ne $ErrorRecord)) {
            Show-PSBarUiError -ErrorRecord $ErrorRecord -Action 'Drift herstellen' -Form $Repair.Owner
            return
        }
        $summary = @($results | ForEach-Object {
                $line = '{0} {1}: {2}' -f [string]$_.HostName, [string]$_.Resource, [string]$_.Status
                if (($_.Status -ne 'Repaired') -and -not [string]::IsNullOrWhiteSpace([string]$_.Message)) { $line += " - $([string]$_.Message)" }
                $line
            }) -join [Environment]::NewLine
        $repaired = @($results | Where-Object { $_.Status -eq 'Repaired' }).Count
        Set-PSBarUiLastAction -Form $Repair.Owner -Text "Drift hersteld ($repaired van $($results.Count))"
        Show-PSBarUiMessage -Icon Information -Owner $Repair.Dialog -Text "Herstellen klaar:$([Environment]::NewLine)$([Environment]::NewLine)$summary"
        $Repair.Dialog.Close()
    }
}
