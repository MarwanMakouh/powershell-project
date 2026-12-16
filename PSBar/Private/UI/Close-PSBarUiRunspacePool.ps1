function Close-PSBarUiRunspacePool {
    <#
    .SYNOPSIS
        Closes the pool of background runspaces of the dashboard.

    .DESCRIPTION
        Closes and releases the pool that Open-PSBarUiRunspacePool started,
        when the dashboard window closes. Without a pool it does nothing; an
        error while closing is only written as verbose text, because the
        window is already gone.

    .EXAMPLE
        Close-PSBarUiRunspacePool

    .EXAMPLE
        try { Show-PSBarUiForm -Form $form } finally { Close-PSBarUiRunspacePool }
    #>
    [CmdletBinding()]
    param ()

    $pool = $script:PSBarUiRunspacePool
    $script:PSBarUiRunspacePool = $null
    if ($null -eq $pool) { return }
    try {
        $pool.Close()
    }
    catch {
        Write-Verbose "Closing the pool of background runspaces: $($_.Exception.Message)"
    }
    finally {
        $pool.Dispose()
    }
}
