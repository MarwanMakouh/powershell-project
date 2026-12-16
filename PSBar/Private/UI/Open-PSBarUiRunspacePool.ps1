function Open-PSBarUiRunspacePool {
    <#
    .SYNOPSIS
        Starts opening the pool of background runspaces of the dashboard, without waiting for it.

    .DESCRIPTION
        Every slow action of the dashboard (reading the stock, the order
        proposal, the status, a synchronization) runs in a runspace with
        the PSBar module loaded (Invoke-PSBarUiBackground). Before version
        1.5.0 each action made a new runspace and loaded the module again,
        which costs a few seconds every time.

        This makes one pool of at most three runspaces, each with the
        module loaded once, and starts opening it with BeginOpen: the
        module loads on another thread while the window is built and
        drawn. Once the pool is open (Opened), every action uses it;
        before that, an action still makes its own runspace, so nothing
        ever waits for the pool.

        The pool is kept in $script:PSBarUiRunspacePool. An open pool is
        left alone. Close-PSBarUiRunspacePool closes it.

    .PARAMETER MaximumRunspaces
        The most actions that run at the same time, 1-8. Default: 3 (the
        tabs that may load together at the start).

    .EXAMPLE
        Open-PSBarUiRunspacePool

    .EXAMPLE
        Open-PSBarUiRunspacePool -MaximumRunspaces 2
    #>
    [CmdletBinding()]
    param (
        [ValidateRange(1, 8)]
        [int]$MaximumRunspaces = 3
    )

    if ($null -ne $script:PSBarUiRunspacePool) { return }
    try {
        $manifest = Join-Path -Path $script:PSBarModuleRoot -ChildPath 'PSBar.psd1'
        $initial  = [System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
        $initial.ImportPSModule([string[]]@($manifest))
        $pool = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspacePool(1, $MaximumRunspaces, $initial, $Host)
        $null = $pool.BeginOpen($null, $null)
        $script:PSBarUiRunspacePool = $pool
        Write-Verbose "Opening a pool of at most $MaximumRunspaces background runspace(s)."
    }
    catch {
        # Not fatal: every action then makes its own runspace, as before.
        Write-Verbose "The pool of background runspaces could not be opened: $($_.Exception.Message)"
        $script:PSBarUiRunspacePool = $null
    }
}
