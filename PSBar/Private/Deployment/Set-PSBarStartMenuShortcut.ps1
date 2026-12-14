function Set-PSBarStartMenuShortcut {
    <#
    .SYNOPSIS
        Makes a shortcut in the start menu of all users, or brings it up to date.

    .DESCRIPTION
        The shortcut is <Name>.lnk in
        $env:ProgramData\Microsoft\Windows\Start Menu\Programs, the start menu
        of every user of this computer. It starts Windows PowerShell 5.1
        ($env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe)
        with -Arguments, in a normal window: with -WindowStyle Hidden in the
        arguments PowerShell hides its console right away and only the
        dashboard stays. Not minimized or hidden in the shortcut itself:
        Windows applies that window state to the first window the process
        shows, which is the dashboard, so it would open minimized.

        A .lnk file is made with the COM object WScript.Shell (CreateShortcut
        and Save): PowerShell has no cmdlet for it, and it is in every Windows.

        Idempotent: a shortcut that exists with the same program and arguments
        is left alone ('Unchanged'). Otherwise it is made ('Created') or
        corrected ('Updated'). Needs administrator rights, because the folder
        is shared by every user. Supports -WhatIf.

        Returns one object with Name, Path and Change.

    .PARAMETER Name
        The name in the start menu, for example 'PSBar Tellen'.

    .PARAMETER Arguments
        The arguments of powershell.exe.

    .PARAMETER Description
        The tooltip of the shortcut.

    .EXAMPLE
        $definition = Get-PSBarShortcutDefinition -HostRole Endpoint
        Set-PSBarStartMenuShortcut -Name $definition.Name -Arguments $definition.Arguments -Description $definition.Description
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([PSCustomObject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9 ._-]{0,63}$')]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Arguments,

        [string]$Description = ''
    )

    $folder  = Join-Path -Path $env:ProgramData -ChildPath 'Microsoft\Windows\Start Menu\Programs'
    $path    = Join-Path -Path $folder -ChildPath "$Name.lnk"
    $program = Join-Path -Path $env:SystemRoot -ChildPath 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $result  = [PSCustomObject]@{ Name = $Name; Path = $path; Change = 'Unchanged' }

    $shell = New-Object -ComObject WScript.Shell
    try {
        $exists = Test-Path -LiteralPath $path -PathType Leaf
        # CreateShortcut opens an existing .lnk, or prepares a new one: nothing is written yet.
        $link = $shell.CreateShortcut($path)
        if ($exists -and ([string]$link.TargetPath -ieq $program) -and ([string]$link.Arguments -ceq $Arguments) -and ([int]$link.WindowStyle -eq 1)) {
            Write-Verbose "The shortcut $path is already correct."
            return $result
        }

        $change = 'Created'
        if ($exists) { $change = 'Updated' }
        if (-not $PSCmdlet.ShouldProcess($path, "$change start menu shortcut to $program $Arguments")) { return }

        if (-not (Test-Path -LiteralPath $folder -PathType Container)) {
            $null = New-Item -Path $folder -ItemType Directory -Force -Confirm:$false -ErrorAction Stop
        }
        $link.TargetPath       = $program
        $link.Arguments        = $Arguments
        $link.Description      = $Description
        $link.WorkingDirectory = $env:ProgramData
        $link.IconLocation     = "$program,0"
        # 1: a normal window. See the description: not 7 (minimized).
        $link.WindowStyle      = 1
        $link.Save()
        $result.Change = $change
    }
    catch {
        throw "The start menu shortcut $path could not be made: $($_.Exception.Message)"
    }
    finally {
        if ([System.Runtime.InteropServices.Marshal]::IsComObject($shell)) {
            $null = [System.Runtime.InteropServices.Marshal]::ReleaseComObject($shell)
        }
    }

    Write-PSBarLog -Message "$($result.Change) the start menu shortcut $path." -Level Info
    $result
}
