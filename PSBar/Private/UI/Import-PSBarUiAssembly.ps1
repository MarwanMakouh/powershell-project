function Import-PSBarUiAssembly {
    <#
    .SYNOPSIS
        Loads WinForms and System.Drawing, and turns on the visual styles.

    .DESCRIPTION
        Add-Type -AssemblyName loads an assembly only once per process, so
        calling this again changes nothing. Works in Windows PowerShell 5.1
        (.NET Framework) and in PowerShell 7 on Windows, which ships WinForms
        with its .NET runtime. On another operating system there is no
        WinForms: then it throws with a clear message.

        EnableVisualStyles gives the controls the look of the current Windows
        version instead of the Windows 95 look; it must happen before the
        first window is made.

    .EXAMPLE
        Import-PSBarUiAssembly
    #>
    [CmdletBinding()]
    param ()

    if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
        throw 'The PSBar dashboard uses WinForms, which only exists on Windows.'
    }
    try {
        Add-Type -AssemblyName System.Windows.Forms, System.Drawing -ErrorAction Stop
    }
    catch {
        throw "WinForms could not be loaded: $($_.Exception.Message)"
    }
    [System.Windows.Forms.Application]::EnableVisualStyles()
}
