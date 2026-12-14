function Test-PSBarStaThread {
    <#
    .SYNOPSIS
        Returns $true when the current thread is a single-threaded apartment (STA).

    .DESCRIPTION
        WinForms needs an STA thread: its controls and dialogs (the clipboard,
        drag and drop, the file dialogs) use COM objects that may only be
        used from the thread that made them. Show-PSBarDashboard asks this
        before it opens a window, and starts itself again with -STA when the
        answer is $false.

        Uses GetApartmentState(): the property ApartmentState gives the same
        value, but .NET marks it as obsolete. A separate function, so the
        tests can replace the answer with a mock.

    .EXAMPLE
        Test-PSBarStaThread

        Returns $true in powershell.exe and pwsh.exe, which start in STA.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param ()

    [System.Threading.Thread]::CurrentThread.GetApartmentState() -eq [System.Threading.ApartmentState]::STA
}
