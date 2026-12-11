function Get-PSBarServiceAccountAccessResource {
    <#
    .SYNOPSIS
        Desired state resource ServiceAccountAccess: the service account may
        use remoting on the bar location and change its data folder.

    .DESCRIPTION
        Severity Critical: the nightly run of the central host connects to
        the bar location as the service account. Without these rights the
        synchronization fails.

          Get   for the ServiceAccount of the desired state:
                  - IsMember: whether it is in the local group Remote
                    Management Users (well-known SID S-1-5-32-580), compared
                    by name and, when the account can be looked up, by SID.
                    $null when the members cannot be read.
                  - HasModify: whether the data folder (DataPath, expanded on
                    the bar location) has an Allow rule with Modify for the
                    account, inherited by subfolders and files, as
                    Set-PSBarFolderPermission gives it.
                Without a ServiceAccount there is nothing to check: Applicable
                is $false.
          Test  no ServiceAccount, or IsMember and HasModify are both $true.
                Members that cannot be read count as drift: the access is not
                proven.
          Set   imports the installed PSBar on the bar location and runs
                Grant-PSBarServiceAccess -RemoteManagement for the data
                folder, as Install-PSBar does. It only adds what is missing.

        See Get-PSBarDesiredStateResource for the contract.

    .EXAMPLE
        $resource = Get-PSBarServiceAccountAccessResource
        Invoke-Command -ComputerName PSBAR-CAFE -ScriptBlock $resource.Get -ArgumentList $desired

        Shows whether the service account has its rights on the cafetaria.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param ()

    @{
        Name      = 'ServiceAccountAccess'
        Severity  = 'Critical'
        SetRunsOn = 'Host'

        Get       = {
            param ($Desired)
            $account  = [string]$Desired.ServiceAccount
            $dataPath = [Environment]::ExpandEnvironmentVariables([string]$Desired.DataPath)
            if ([string]::IsNullOrWhiteSpace($account)) {
                return (New-Object -TypeName PSObject -Property @{
                        Applicable = $false; Account = $null; DataPath = $dataPath; IsMember = $null; HasModify = $null
                    })
            }

            # The SID, when the account can be looked up; otherwise only the name is compared.
            $sid = $null
            try {
                $sid = (New-Object -TypeName System.Security.Principal.NTAccount -ArgumentList $account).Translate([System.Security.Principal.SecurityIdentifier]).Value
            }
            catch {
                $sid = $null
            }
            $sameAccount = {
                param ($Value)
                ([string]$Value -eq $account) -or (($null -ne $sid) -and ([string]$Value -eq $sid))
            }

            $isMember = $null
            try {
                $members  = @(Get-LocalGroupMember -SID 'S-1-5-32-580' -ErrorAction Stop)
                $isMember = @($members | Where-Object { (& $sameAccount $_.Name) -or (& $sameAccount $_.SID) }).Count -gt 0
            }
            catch {
                $isMember = $null
            }

            $hasModify = $false
            if (Test-Path -LiteralPath $dataPath -PathType Container) {
                $acl = Get-Acl -LiteralPath $dataPath -ErrorAction Stop
                $modify  = [System.Security.AccessControl.FileSystemRights]::Modify
                $inherit = [System.Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit'
                $allow   = [System.Security.AccessControl.AccessControlType]::Allow
                $hasModify = @($acl.Access | Where-Object {
                        (& $sameAccount $_.IdentityReference.Value) -and
                        ($_.AccessControlType -eq $allow) -and
                        (($_.FileSystemRights -band $modify) -eq $modify) -and
                        (($_.InheritanceFlags -band $inherit) -eq $inherit)
                    }).Count -gt 0
            }

            New-Object -TypeName PSObject -Property @{
                Applicable = $true
                Account    = $account
                DataPath   = $dataPath
                IsMember   = $isMember
                HasModify  = $hasModify
            }
        }

        Test      = {
            param ($Desired, $Actual)
            if ([string]::IsNullOrWhiteSpace([string]$Desired.ServiceAccount)) { return $true }
            ($Actual.IsMember -eq $true) -and ($Actual.HasModify -eq $true)
        }

        Set       = {
            param ($Desired)
            if ([string]::IsNullOrWhiteSpace([string]$Desired.ServiceAccount)) { return }
            $dataPath = [Environment]::ExpandEnvironmentVariables([string]$Desired.DataPath)
            $module = Import-Module -Name PSBar -PassThru -ErrorAction Stop
            $null = & $module {
                param ($account, $path)
                Grant-PSBarServiceAccess -Account $account -Path $path -RemoteManagement -ErrorAction Stop
            } $Desired.ServiceAccount $dataPath
        }

        Report    = {
            param ($Desired, $Actual)
            if ([string]::IsNullOrWhiteSpace([string]$Desired.ServiceAccount)) {
                return @{ Expected = 'no service account'; Actual = 'nothing to check' }
            }
            $text = { param ($value) if ($value -eq $true) { 'yes' } elseif ($value -eq $false) { 'no' } else { 'unknown' } }
            $found = 'unknown'
            if ($null -ne $Actual) {
                $found = "member of Remote Management Users: $(& $text $Actual.IsMember); Modify on $($Actual.DataPath): $(& $text $Actual.HasModify)"
            }
            @{ Expected = "$($Desired.ServiceAccount) in Remote Management Users, with Modify on $($Desired.DataPath)"; Actual = $found }
        }
    }
}
