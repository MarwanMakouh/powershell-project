function Get-PSBarStartMenuShortcutResource {
    <#
    .SYNOPSIS
        Desired state resource StartMenuShortcut: the shortcut to the
        dashboard is in the start menu of the bar location.

    .DESCRIPTION
        Severity Warning: without the shortcut PSBar works as before, but the
        bar employee cannot start the dashboard from the start menu.
        Install-PSBar makes it; this resource notices when it was removed or
        changed (version 1.4.0).

          Get   reads <ShortcutName>.lnk in the start menu of all users
                ($env:ProgramData\Microsoft\Windows\Start Menu\Programs) with
                the COM object WScript.Shell: whether it exists, the file
                name of its program and its arguments
          Test  it exists, starts ShortcutProgram (powershell.exe) and has
                exactly ShortcutArguments
          Set   imports the installed PSBar on the bar location and runs
                Set-PSBarStartMenuShortcut with the name and arguments of the
                desired state, as Install-PSBar does

        See Get-PSBarDesiredStateResource for the contract.

    .EXAMPLE
        $resource = Get-PSBarStartMenuShortcutResource
        Invoke-Command -ComputerName PSBAR-CAFE -ScriptBlock $resource.Get -ArgumentList $desired

        Reads the shortcut of the cafetaria.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param ()

    @{
        Name      = 'StartMenuShortcut'
        Severity  = 'Warning'
        SetRunsOn = 'Host'

        Get       = {
            param ($Desired)
            $path = Join-Path -Path $env:ProgramData -ChildPath "Microsoft\Windows\Start Menu\Programs\$([string]$Desired.ShortcutName).lnk"
            $actual = New-Object -TypeName PSObject -Property @{ Path = $path; Exists = $false; Program = ''; Arguments = '' }
            if (Test-Path -LiteralPath $path -PathType Leaf) {
                $shell = New-Object -ComObject WScript.Shell
                try {
                    $link = $shell.CreateShortcut($path)
                    $actual.Exists    = $true
                    $actual.Program   = Split-Path -Path ([string]$link.TargetPath) -Leaf
                    $actual.Arguments = [string]$link.Arguments
                }
                finally {
                    if ([System.Runtime.InteropServices.Marshal]::IsComObject($shell)) {
                        $null = [System.Runtime.InteropServices.Marshal]::ReleaseComObject($shell)
                    }
                }
            }
            $actual
        }

        Test      = {
            param ($Desired, $Actual)
            ([bool]$Actual.Exists) -and ([string]$Actual.Program -ieq [string]$Desired.ShortcutProgram) -and
            ([string]$Actual.Arguments -ceq [string]$Desired.ShortcutArguments)
        }

        Set       = {
            param ($Desired)
            $module = Import-Module -Name PSBar -PassThru -ErrorAction Stop
            $null = & $module {
                param ($name, $arguments)
                $definition = Get-PSBarShortcutDefinition -HostRole Endpoint
                Set-PSBarStartMenuShortcut -Name $name -Arguments $arguments -Description $definition.Description -Confirm:$false -ErrorAction Stop
            } $Desired.ShortcutName $Desired.ShortcutArguments
        }

        Report    = {
            param ($Desired, $Actual)
            $found = 'unknown'
            if ($null -ne $Actual) {
                if (-not $Actual.Exists) { $found = 'missing' }
                else { $found = "$($Actual.Program) $($Actual.Arguments)" }
            }
            @{ Expected = "shortcut '$($Desired.ShortcutName)' to $($Desired.ShortcutProgram) $($Desired.ShortcutArguments)"; Actual = $found }
        }
    }
}
