function Get-PSBarRoleGroupAccessResource {
    <#
    .SYNOPSIS
        Desired state resource RoleGroupAccess: the groups of the PSBar roles
        may change the data and log folders of the bar location.

    .DESCRIPTION
        Severity Critical: without these rights a bar employee cannot save a
        count or a delivery ("attempt to write a readonly database"), neither
        in the dashboard nor in the console (version 1.4.0).

          Get   for every group of RoleGroups: is there an allow rule with
                Modify, inherited by subfolders and files, on DataPath and on
                LogPath (expanded on the bar location)? The group is compared
                by name and by SID. Returns the missing rights as text, for
                example 'BAR\PSBar-Tellers on C:\ProgramData\PSBar\data'
          Test  no right is missing
          Set   imports the installed PSBar on the bar location and runs
                Grant-PSBarRoleAccess for DataPath and LogPath, as
                Install-PSBar does

        See Get-PSBarDesiredStateResource for the contract.

    .EXAMPLE
        $resource = Get-PSBarRoleGroupAccessResource
        Invoke-Command -ComputerName PSBAR-CAFE -ScriptBlock $resource.Get -ArgumentList $desired

        Lists the rights the role groups miss on the cafetaria.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param ()

    @{
        Name      = 'RoleGroupAccess'
        Severity  = 'Critical'
        SetRunsOn = 'Host'

        Get       = {
            param ($Desired)
            $folders = @(@($Desired.DataPath, $Desired.LogPath) | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) } |
                         ForEach-Object { [Environment]::ExpandEnvironmentVariables([string]$_) })
            $modify  = [System.Security.AccessControl.FileSystemRights]::Modify
            $inherit = [System.Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit'
            $allow   = [System.Security.AccessControl.AccessControlType]::Allow
            $missing = New-Object -TypeName System.Collections.ArrayList

            foreach ($group in @($Desired.RoleGroups)) {
                $name = [string]$group
                if ([string]::IsNullOrWhiteSpace($name)) { continue }
                $sid = $null
                try {
                    $sid = (New-Object -TypeName System.Security.Principal.NTAccount -ArgumentList $name).Translate([System.Security.Principal.SecurityIdentifier]).Value
                }
                catch {
                    $null = $missing.Add("$name (not found)")
                    continue
                }
                foreach ($folder in $folders) {
                    $present = $false
                    if (Test-Path -LiteralPath $folder -PathType Container) {
                        $acl = Get-Acl -LiteralPath $folder -ErrorAction Stop
                        $present = @($acl.Access | Where-Object {
                                (([string]$_.IdentityReference.Value -eq $name) -or ([string]$_.IdentityReference.Value -eq $sid)) -and
                                ($_.AccessControlType -eq $allow) -and
                                (($_.FileSystemRights -band $modify) -eq $modify) -and
                                (($_.InheritanceFlags -band $inherit) -eq $inherit)
                            }).Count -gt 0
                    }
                    if (-not $present) { $null = $missing.Add("$name on $folder") }
                }
            }
            New-Object -TypeName PSObject -Property @{ Folders = $folders; Missing = $missing.ToArray() }
        }

        Test      = {
            param ($Desired, $Actual)
            if (@($Desired.RoleGroups | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) }).Count -eq 0) { return $true }
            ($null -ne $Actual) -and (@($Actual.Missing).Count -eq 0)
        }

        Set       = {
            param ($Desired)
            $folders = @(@($Desired.DataPath, $Desired.LogPath) | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) } |
                         ForEach-Object { [Environment]::ExpandEnvironmentVariables([string]$_) })
            $module = Import-Module -Name PSBar -PassThru -ErrorAction Stop
            $null = & $module {
                param ($paths)
                Grant-PSBarRoleAccess -Path $paths -ErrorAction Stop
            } $folders
        }

        Report    = {
            param ($Desired, $Actual)
            $found = 'unknown'
            if ($null -ne $Actual) {
                if (@($Actual.Missing).Count -eq 0) { $found = 'all present' }
                else { $found = "missing: $(@($Actual.Missing) -join '; ')" }
            }
            @{ Expected = "Modify on $($Desired.DataPath) and $($Desired.LogPath) for $(@($Desired.RoleGroups) -join ', ')"; Actual = $found }
        }
    }
}
