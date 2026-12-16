function Invoke-PSBarUiBackground {
    <#
    .SYNOPSIS
        Runs a slow action of the dashboard in a separate runspace, without
        freezing the window.

    .DESCRIPTION
        The window has one thread, the UI thread. While a command runs on that
        thread, Windows gets no answer from the window: it does not repaint,
        cannot be moved, and after a few seconds shows "Not responding". A
        synchronization or a remote check can take minutes, so such an action
        runs elsewhere:

          1. a runspace (a separate PowerShell environment with its own
             thread) with the PSBar module loaded, from the same folder as
             this module: one of the shared pool of
             Open-PSBarUiRunspacePool once it is open, otherwise a new one
          2. the scriptblock runs there, started with BeginInvoke: the call
             returns at once
          3. while it runs: -Control is disabled (no second click) and the
             window shows the wait cursor
          4. a System.Windows.Forms.Timer checks every -IntervalMilliseconds
             whether it is done. That timer ticks on the UI thread, through
             the message loop, so the completion runs where it may touch the
             controls; a control may only be changed from the thread that
             made it
          5. when done: Complete-PSBarUiBackground collects the output and
             the first error, frees the runspace, restores the control and
             the cursor, and calls -OnComplete with the result and the error

        The scriptblock is sent as text and runs in the other runspace: it
        sees the public PSBar commands, but not the variables or private
        functions of the caller. Give values with -ArgumentList.

        Loading the module in a new runspace takes a second or two. Since
        version 1.5.0 the shared pool loads it once, while the window is
        built, so later actions start at once.

    .PARAMETER ScriptBlock
        The work, for example { param ($name) Get-PSBarStock -Location $name }.

    .PARAMETER ArgumentList
        Values for the parameters of the scriptblock.

    .PARAMETER OnComplete
        Called on the UI thread when the work is done, with three arguments:
        the output (an array, maybe empty), the error (an ErrorRecord, or
        $null when it succeeded) and -Context. An error in OnComplete itself
        is shown with Show-PSBarUiError.

    .PARAMETER Context
        Anything the callback needs, for example the hashtable with the
        controls of the tab: the callback runs after the caller returned,
        so it cannot use the variables of the caller. Optional.

    .PARAMETER Control
        The button (or other control) that started the action: disabled
        while it runs. Optional.

    .PARAMETER Form
        The dashboard window: shows the wait cursor while it runs. Optional.

    .PARAMETER IntervalMilliseconds
        How often the timer checks, 20-5000 ms. Default: 100.

    .EXAMPLE
        Invoke-PSBarUiBackground -ScriptBlock { Test-PSBarEndpoint } -Control $button -Form $form -OnComplete {
            param ($Result, $ErrorRecord)
            if ($ErrorRecord) { Show-PSBarUiError -ErrorRecord $ErrorRecord -Action 'De status ophalen' -Form $form }
        }
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [scriptblock]$ScriptBlock,

        [object[]]$ArgumentList,

        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [scriptblock]$OnComplete,

        [object]$Control,

        [object]$Form,

        [object]$Context,

        [ValidateRange(20, 5000)]
        [int]$IntervalMilliseconds = 100
    )

    $state = @{
        PowerShell        = $null
        Runspace          = $null
        Handle            = $null
        Timer             = $null
        OnComplete        = $OnComplete
        Context           = $Context
        Control           = $Control
        Form              = $Form
        ControlWasEnabled = $true
        StartFailure      = $null
    }

    # --- While it runs: no second click, a wait cursor ------------------------------------
    if ($null -ne $Control) {
        $state.ControlWasEnabled = [bool]$Control.Enabled
        $Control.Enabled = $false
    }
    if ($null -ne $Form) { $Form.UseWaitCursor = $true }

    # --- A runspace with the module, the work started with BeginInvoke ---------------------
    try {
        $state.PowerShell = [System.Management.Automation.PowerShell]::Create()
        $pool = $script:PSBarUiRunspacePool
        if (($null -ne $pool) -and ($pool.RunspacePoolStateInfo.State -eq [System.Management.Automation.Runspaces.RunspacePoolState]::Opened)) {
            # The shared pool, with the module already loaded (version 1.5.0).
            $state.PowerShell.RunspacePool = $pool
        }
        else {
            # No pool, or not open yet: an own runspace that loads the module.
            $manifest = Join-Path -Path $script:PSBarModuleRoot -ChildPath 'PSBar.psd1'
            $initial  = [System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
            $initial.ImportPSModule([string[]]@($manifest))
            $state.Runspace = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspace($initial)
            $state.Runspace.Open()
            $state.PowerShell.Runspace = $state.Runspace
        }
        $null = $state.PowerShell.AddScript($ScriptBlock.ToString())
        if ($PSBoundParameters.ContainsKey('ArgumentList')) {
            foreach ($argument in $ArgumentList) { $null = $state.PowerShell.AddArgument($argument) }
        }
        $state.Handle = $state.PowerShell.BeginInvoke()
    }
    catch {
        # It did not even start: finish at once, with this error.
        $state.StartFailure = $_
        Complete-PSBarUiBackground -State $state
        return
    }

    # --- A timer on the UI thread checks whether it is done ---------------------------------
    $timer = New-Object -TypeName System.Windows.Forms.Timer
    $timer.Interval = $IntervalMilliseconds
    $timer.Tag      = $state
    $state.Timer    = $timer
    # The handler runs later, after this function returned: it only uses what
    # the timer itself carries in its Tag.
    $timer.Add_Tick({
            param ($source)
            $running = $source.Tag
            if (-not $running.Handle.IsCompleted) { return }
            $source.Stop()
            Complete-PSBarUiBackground -State $running
        })
    $timer.Start()
}
