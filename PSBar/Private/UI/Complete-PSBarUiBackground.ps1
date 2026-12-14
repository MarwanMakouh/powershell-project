function Complete-PSBarUiBackground {
    <#
    .SYNOPSIS
        Finishes an action of Invoke-PSBarUiBackground: result, cleanup and callback.

    .DESCRIPTION
        Called on the UI thread, by the timer of Invoke-PSBarUiBackground once
        the work is done (or at once when it could not start). In this order:

          1. EndInvoke collects the output. A terminating error (throw, or
             -ErrorAction Stop) comes out of EndInvoke as an exception: the
             ErrorRecord inside it is kept. Otherwise the first error of the
             error stream (Write-Error) counts as the error
          2. the PowerShell instance, the runspace and the timer are disposed,
             also when step 1 failed
          3. the control gets its Enabled state back, the window its normal
             cursor
          4. OnComplete is called with the output, the error ($null when it
             succeeded) and the Context of the caller. An error in OnComplete is shown with
             Show-PSBarUiError instead of being lost in an event handler

        A separate function, so the tests can run it without a timer and
        without a window.

    .PARAMETER State
        The hashtable of Invoke-PSBarUiBackground: PowerShell, Runspace,
        Handle, Timer, OnComplete, Context, Control, Form, ControlWasEnabled
        and StartFailure.

    .EXAMPLE
        Complete-PSBarUiBackground -State $source.Tag
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [hashtable]$State
    )

    $output  = @()
    $failure = $State.StartFailure
    try {
        if (($null -eq $failure) -and ($null -ne $State.PowerShell) -and ($null -ne $State.Handle)) {
            try {
                $output = @($State.PowerShell.EndInvoke($State.Handle))
                if ($State.PowerShell.Streams.Error.Count -gt 0) {
                    $failure = $State.PowerShell.Streams.Error[0]
                }
            }
            catch {
                # EndInvoke wraps the error of the script: keep the original ErrorRecord.
                $failure = $_
                $inner = $_.Exception.InnerException
                if (($null -ne $inner) -and ($null -ne $inner.PSObject.Properties['ErrorRecord']) -and ($null -ne $inner.ErrorRecord)) {
                    $failure = $inner.ErrorRecord
                }
            }
        }
    }
    finally {
        if ($null -ne $State.PowerShell) { $State.PowerShell.Dispose() }
        if ($null -ne $State.Runspace) { $State.Runspace.Dispose() }
        if ($null -ne $State.Timer) { $State.Timer.Dispose() }
        if ($null -ne $State.Control) { $State.Control.Enabled = [bool]$State.ControlWasEnabled }
        if ($null -ne $State.Form) { $State.Form.UseWaitCursor = $false }
    }

    try {
        & $State.OnComplete $output $failure $State.Context
    }
    catch {
        Show-PSBarUiError -ErrorRecord $_ -Action 'Het resultaat verwerken' -Form $State.Form
    }
}
