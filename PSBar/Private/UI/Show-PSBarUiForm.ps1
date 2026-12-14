function Show-PSBarUiForm {
    <#
    .SYNOPSIS
        Shows a window and waits until it is closed, then frees it.

    .DESCRIPTION
        ShowDialog runs the message loop of WinForms on this thread: clicks,
        typing, repainting and the ticks of a System.Windows.Forms.Timer are
        handled here until the window closes. Afterwards the window and its
        controls are disposed.

        A separate function, so the tests of Show-PSBarDashboard can replace
        it with a mock and never open a window.

    .PARAMETER Form
        The window, from New-PSBarDashboardForm.

    .EXAMPLE
        Show-PSBarUiForm -Form $form
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$Form
    )

    try {
        $null = $Form.ShowDialog()
    }
    finally {
        $Form.Dispose()
    }
}
