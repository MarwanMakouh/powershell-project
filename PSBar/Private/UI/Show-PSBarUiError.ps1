function Show-PSBarUiError {
    <#
    .SYNOPSIS
        Shows an error of the dashboard to the user and writes it to the log.

    .DESCRIPTION
        The one place where the dashboard handles an error:

          - the message box shows "<Action> failed:" and the message of
            ConvertTo-PSBarUiMessage: what went wrong, never a stack trace
          - Write-PSBarLog writes the same message at level Error, and the
            script stack trace at level Debug (only with LogLevel Debug), so an
            administrator can still find where it happened
          - with -Form, the status bar shows the action as failed

    .PARAMETER ErrorRecord
        The error: an ErrorRecord ($_ in a catch block), an exception or a
        text.

    .PARAMETER Action
        What the user was doing, as a short phrase, for example
        'De telling opslaan'. Shown in the box, the log and the status bar.

    .PARAMETER Form
        The dashboard window, for the status bar and as owner of the box.
        Optional: before the window exists there is none.

    .EXAMPLE
        try { Get-PSBarStock -ErrorAction Stop } catch { Show-PSBarUiError -ErrorRecord $_ -Action 'De voorraad ophalen' -Form $form }
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [object]$ErrorRecord,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Action,

        [object]$Form
    )

    $message = ConvertTo-PSBarUiMessage -InputObject $ErrorRecord
    Write-PSBarLog -Message "Dashboard: '$Action' failed: $message" -Level Error -Source 'Show-PSBarDashboard'
    if (($ErrorRecord -is [System.Management.Automation.ErrorRecord]) -and $ErrorRecord.ScriptStackTrace) {
        Write-PSBarLog -Message "Dashboard: stack trace of '$Action': $($ErrorRecord.ScriptStackTrace -replace '\r?\n', ' | ')" -Level Debug -Source 'Show-PSBarDashboard'
    }

    if ($null -ne $Form) {
        Set-PSBarUiLastAction -Form $Form -Text "$Action mislukt"
    }
    Show-PSBarUiMessage -Text "$Action is niet gelukt:$([Environment]::NewLine)$([Environment]::NewLine)$message" -Title 'PSBar' -Icon Error -Owner $Form
}
