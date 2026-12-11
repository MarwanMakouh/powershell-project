#Requires -Version 5.1
#Requires -Modules ActiveDirectory
<#
.SYNOPSIS
    Creates the PSBar OUs, groups and accounts in Active Directory.

.DESCRIPTION
    Run this script on DC01, after Install-PSBarLabDomain.ps1 and the restart
    that follows it, as a domain administrator: locally, or from the Hyper-V
    host with PowerShell Direct (see docs/lab.md). Based on docs/lab.md it
    creates:

    - OU PSBar with the child OUs Groups, Users and ServiceAccounts
    - the groups PSBar-Tellers, PSBar-Managers and PSBar-Admins
    - the service account svc-psbar, member of PSBar-Managers: the scheduled
      synchronization needs the Manager role (Sync-PSBarData, and on the bar
      locations Export-PSBarPendingData, Complete-PSBarSync and
      Import-PSBarCatalog). It is no administrator anywhere: Install-PSBar
      gives it only Remote Management Users and Modify on the PSBar folders
    - the test users test.teller (member of PSBar-Tellers) and test.manager
      (member of PSBar-Managers)
    - the group PSBar-Endpoints (version 1.2.0) with the computers of the
      bar locations as members: PSBAR-CAFE (description 'Cafetaria') and
      PSBAR-AFD1 (description 'Afdelingsbar'). With EndpointSource 'ADGroup'
      the central host takes its bar locations from this group, and the
      description becomes the LocationName. A computer that has not joined
      the domain yet is skipped with a warning: run the script again after
      Join-PSBarLabDomain.ps1.

    Passwords come from the -...Password parameters. A password that is not
    given is asked with Get-Credential, only for an account that does not
    exist yet. No password is stored in this script.

    The script is idempotent: existing objects and memberships are skipped
    with a message. Running it again on a lab made with an older version adds
    only what is missing, such as svc-psbar in PSBar-Managers.
    At the end it returns one object per item with its name, type, OU and
    status (Created, Skipped or WhatIf).

.PARAMETER ServiceAccountPassword
    Password for the new account svc-psbar, as a SecureString.

.PARAMETER TellerPassword
    Password for the new test user test.teller, as a SecureString.

.PARAMETER ManagerPassword
    Password for the new test user test.manager, as a SecureString.

.EXAMPLE
    .\Initialize-PSBarLabDirectory.ps1

    Creates all missing objects and shows the overview.

.EXAMPLE
    .\Initialize-PSBarLabDirectory.ps1 -WhatIf | Format-Table -AutoSize

    Shows which objects would be created, without changing anything.

.EXAMPLE
    $svc = Read-Host -Prompt 'Password svc-psbar' -AsSecureString
    $tel = Read-Host -Prompt 'Password test.teller' -AsSecureString
    $man = Read-Host -Prompt 'Password test.manager' -AsSecureString
    .\Initialize-PSBarLabDirectory.ps1 -ServiceAccountPassword $svc -TellerPassword $tel -ManagerPassword $man

    Creates everything without any question.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [ValidateNotNull()]
    [securestring]$ServiceAccountPassword,

    [ValidateNotNull()]
    [securestring]$TellerPassword,

    [ValidateNotNull()]
    [securestring]$ManagerPassword
)

# Show progress messages by default, unless the caller chose otherwise.
if (-not $PSBoundParameters.ContainsKey('InformationAction')) {
    $InformationPreference = 'Continue'
}

function Find-LabADObject {
    <#
    .SYNOPSIS
        Returns an AD object, or $null when it does not exist.

    .DESCRIPTION
        The Get-AD* cmdlets throw an error when an object is not found. This
        function turns "not found" into $null, so the caller can use a simple
        if. Any other error (no connection, no permission) is not caught.

    .PARAMETER Type
        The kind of object to look for.

    .PARAMETER Identity
        Distinguished name for an OU, sAMAccountName for a group or user.

    .EXAMPLE
        Find-LabADObject -Type Group -Identity 'PSBar-Tellers'
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateSet('OrganizationalUnit', 'Group', 'User', 'Computer')]
        [string]$Type,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Identity
    )

    try {
        switch ($Type) {
            'OrganizationalUnit' { Get-ADOrganizationalUnit -Identity $Identity -ErrorAction Stop }
            'Group'              { Get-ADGroup -Identity $Identity -ErrorAction Stop }
            'User'               { Get-ADUser -Identity $Identity -ErrorAction Stop }
            'Computer'           { Get-ADComputer -Identity $Identity -Properties Description -ErrorAction Stop }
        }
    }
    catch [Microsoft.ActiveDirectory.Management.ADIdentityNotFoundException] {
        $null
    }
}

function Get-ParentPath {
    <#
    .SYNOPSIS
        Returns the distinguished name of the container of an AD object.

    .PARAMETER DistinguishedName
        The distinguished name of the object.

    .EXAMPLE
        Get-ParentPath -DistinguishedName 'CN=PSBar-Admins,OU=Groups,OU=PSBar,DC=bar,DC=lab'

        Returns 'OU=Groups,OU=PSBar,DC=bar,DC=lab'.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$DistinguishedName
    )

    # Remove the first part up to the first comma that is not escaped ('\,').
    $DistinguishedName -replace '^.+?(?<!\\),', ''
}

function New-ResultRecord {
    <#
    .SYNOPSIS
        Creates one line of the overview that the script returns.

    .PARAMETER Name
        Name of the object.

    .PARAMETER Type
        Kind of object.

    .PARAMETER OU
        Distinguished name of the OU the object is in.

    .PARAMETER Status
        What the script did with the object.

    .EXAMPLE
        New-ResultRecord -Name 'PSBar' -Type 'OrganizationalUnit' -OU 'DC=bar,DC=lab' -Status 'Created'
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [ValidateSet('OrganizationalUnit', 'Group', 'User', 'ServiceAccount', 'GroupMembership', 'ComputerDescription')]
        [string]$Type,

        [Parameter(Mandatory = $true)]
        [string]$OU,

        [Parameter(Mandatory = $true)]
        [ValidateSet('Created', 'Updated', 'Skipped', 'WhatIf')]
        [string]$Status
    )

    [PSCustomObject]@{
        Name   = $Name
        Type   = $Type
        OU     = $OU
        Status = $Status
    }
}

# --- Domain and plan (see docs/lab.md) -------------------------------------------
try {
    $domain = Get-ADDomain -ErrorAction Stop
}
catch {
    throw "Could not read the domain: $($_.Exception.Message)"
}

$rootOu = "OU=PSBar,$($domain.DistinguishedName)"
$ouPaths = @{
    Groups          = "OU=Groups,$rootOu"
    Users           = "OU=Users,$rootOu"
    ServiceAccounts = "OU=ServiceAccounts,$rootOu"
}

# Parents before children: PSBar must exist before its child OUs.
$ouPlan = @(
    @{ Name = 'PSBar';           Path = $domain.DistinguishedName }
    @{ Name = 'Groups';          Path = $rootOu }
    @{ Name = 'Users';           Path = $rootOu }
    @{ Name = 'ServiceAccounts'; Path = $rootOu }
)

$groupPlan = [ordered]@{
    'PSBar-Tellers'  = 'PSBar: enter stock counts and deliveries'
    'PSBar-Managers' = 'PSBar: manage orders and view reports'
    'PSBar-Admins'   = 'PSBar: deploy, schedule tasks and configure locations'
    'PSBar-Endpoints' = 'PSBar: the computers of the bar locations (EndpointSource ADGroup)'
}

# The bar locations: computer name and the description that becomes their LocationName.
# The same names as Endpoints in the configuration of the lab, so switching
# EndpointSource to 'ADGroup' changes no LocationName and gives no drift.
$endpointPlan = @(
    @{ Name = 'PSBAR-CAFE'; Description = 'Cafetaria' }
    @{ Name = 'PSBAR-AFD1'; Description = 'Afdelingsbar' }
)

$accountPlan = @(
    @{ SamAccountName = 'svc-psbar';    DisplayName = 'PSBar service account'; Type = 'ServiceAccount'
       Path = $ouPaths.ServiceAccounts; Group = 'PSBar-Managers'; Description = 'Runs the PSBar scheduled tasks'
       Password = $ServiceAccountPassword }
    @{ SamAccountName = 'test.teller';  DisplayName = 'Test Teller';           Type = 'User'
       Path = $ouPaths.Users;           Group = 'PSBar-Tellers';  Description = 'PSBar test user (teller)'
       Password = $TellerPassword }
    @{ SamAccountName = 'test.manager'; DisplayName = 'Test Manager';          Type = 'User'
       Path = $ouPaths.Users;           Group = 'PSBar-Managers'; Description = 'PSBar test user (manager)'
       Password = $ManagerPassword }
)

$results = New-Object -TypeName 'System.Collections.Generic.List[object]'

# --- Organizational units ---------------------------------------------------------
foreach ($ou in $ouPlan) {
    $dn = "OU=$($ou.Name),$($ou.Path)"

    if (Find-LabADObject -Type OrganizationalUnit -Identity $dn) {
        Write-Information "[skip]   OU $dn already exists."
        $status = 'Skipped'
    }
    elseif ($PSCmdlet.ShouldProcess($dn, 'Create organizational unit')) {
        try {
            New-ADOrganizationalUnit -Name $ou.Name -Path $ou.Path -ProtectedFromAccidentalDeletion $true -ErrorAction Stop
        }
        catch {
            throw "Could not create OU ${dn}: $($_.Exception.Message)"
        }
        Write-Information "[create] OU $dn."
        $status = 'Created'
    }
    else {
        $status = 'WhatIf'
    }
    $results.Add((New-ResultRecord -Name $ou.Name -Type OrganizationalUnit -OU $ou.Path -Status $status))
}

# --- Groups -------------------------------------------------------------------------
foreach ($groupName in $groupPlan.Keys) {
    $existing = Find-LabADObject -Type Group -Identity $groupName

    if ($existing) {
        $location = Get-ParentPath -DistinguishedName $existing.DistinguishedName
        Write-Information "[skip]   Group $groupName already exists in $location."
        $status = 'Skipped'
    }
    elseif ($PSCmdlet.ShouldProcess($groupName, "Create security group in $($ouPaths.Groups)")) {
        try {
            New-ADGroup -Name $groupName -SamAccountName $groupName -GroupScope Global -GroupCategory Security `
                -Path $ouPaths.Groups -Description $groupPlan[$groupName] -ErrorAction Stop
        }
        catch {
            throw "Could not create group ${groupName}: $($_.Exception.Message)"
        }
        Write-Information "[create] Group $groupName."
        $location = $ouPaths.Groups
        $status = 'Created'
    }
    else {
        $location = $ouPaths.Groups
        $status = 'WhatIf'
    }
    $results.Add((New-ResultRecord -Name $groupName -Type Group -OU $location -Status $status))
}

# --- Service account and test users ----------------------------------------------------
foreach ($account in $accountPlan) {
    $sam      = $account.SamAccountName
    $existing = Find-LabADObject -Type User -Identity $sam

    if ($existing) {
        $location = Get-ParentPath -DistinguishedName $existing.DistinguishedName
        Write-Information "[skip]   Account $sam already exists in $location."
        $status = 'Skipped'
    }
    elseif ($PSCmdlet.ShouldProcess($sam, "Create account in $($account.Path)")) {
        # A password given as parameter needs no question (works remotely);
        # otherwise ask. Only the password is used; the user name is fixed.
        $accountPassword = $account.Password
        if ($null -eq $accountPassword) {
            $credential = Get-Credential -UserName $sam -Message "Password for the new account $sam"
            if ($null -eq $credential) {
                throw "No password given for $sam. Nothing was created for this account, run the script again."
            }
            $accountPassword = $credential.Password
        }

        $isService = ($account.Type -eq 'ServiceAccount')
        $userParameters = @{
            Name                 = $sam
            SamAccountName       = $sam
            UserPrincipalName    = "$sam@$($domain.DNSRoot)"
            DisplayName          = $account.DisplayName
            Description          = $account.Description
            Path                 = $account.Path
            AccountPassword      = $accountPassword
            Enabled              = $true
            PasswordNeverExpires = $isService  # a scheduled task must not stop when the password expires
            CannotChangePassword = $isService
        }

        try {
            New-ADUser @userParameters -ErrorAction Stop
        }
        catch {
            # If the password is rejected (complexity policy), New-ADUser can
            # leave a disabled account behind. Remove it, so the next run does
            # not skip a broken account.
            $partial = Find-LabADObject -Type User -Identity $sam
            if ($partial) {
                Remove-ADUser -Identity $partial -Confirm:$false -ErrorAction SilentlyContinue
            }
            throw "Could not create account ${sam}: $($_.Exception.Message)"
        }
        Write-Information "[create] Account $sam."
        $location = $account.Path
        $status = 'Created'
    }
    else {
        $location = $account.Path
        $status = 'WhatIf'
    }
    $results.Add((New-ResultRecord -Name $sam -Type $account.Type -OU $location -Status $status))

    # --- Group membership ---
    if ($account.Group) {
        $group    = Find-LabADObject -Type Group -Identity $account.Group
        $user     = Find-LabADObject -Type User -Identity $sam
        $isMember = $false
        if ($group -and $user) {
            $members  = @(Get-ADGroupMember -Identity $group -ErrorAction Stop)
            $isMember = (@($members | Where-Object { $_.SamAccountName -eq $sam }).Count -gt 0)
        }
        $memberName = "$sam -> $($account.Group)"
        $location   = $ouPaths.Groups
        if ($group) {
            $location = Get-ParentPath -DistinguishedName $group.DistinguishedName
        }

        if ($isMember) {
            Write-Information "[skip]   $sam is already a member of $($account.Group)."
            $status = 'Skipped'
        }
        elseif ($PSCmdlet.ShouldProcess($account.Group, "Add member $sam")) {
            try {
                Add-ADGroupMember -Identity $account.Group -Members $sam -ErrorAction Stop
            }
            catch {
                throw "Could not add $sam to $($account.Group): $($_.Exception.Message)"
            }
            Write-Information "[create] $sam added to $($account.Group)."
            $status = 'Created'
        }
        else {
            $status = 'WhatIf'
        }
        $results.Add((New-ResultRecord -Name $memberName -Type GroupMembership -OU $location -Status $status))
    }
}

# --- The computers of the bar locations: description and PSBar-Endpoints ------------------
foreach ($endpoint in $endpointPlan) {
    $name     = $endpoint.Name
    $computer = Find-LabADObject -Type Computer -Identity $name
    if ($null -eq $computer) {
        Write-Warning "Computer $name is not in the domain yet. Run this script again after Join-PSBarLabDomain.ps1."
        $results.Add((New-ResultRecord -Name "$name description" -Type ComputerDescription -OU '(not in the domain yet)' -Status Skipped))
        $results.Add((New-ResultRecord -Name "$name -> PSBar-Endpoints" -Type GroupMembership -OU $ouPaths.Groups -Status Skipped))
        continue
    }
    $location = Get-ParentPath -DistinguishedName $computer.DistinguishedName

    # The description becomes the LocationName.
    if ([string]$computer.Description -ceq $endpoint.Description) {
        Write-Information "[skip]   $name already has the description '$($endpoint.Description)'."
        $status = 'Skipped'
    }
    elseif ($PSCmdlet.ShouldProcess($name, "Set description '$($endpoint.Description)'")) {
        try {
            Set-ADComputer -Identity $computer -Description $endpoint.Description -ErrorAction Stop
        }
        catch {
            throw "Could not set the description of ${name}: $($_.Exception.Message)"
        }
        Write-Information "[update] $name description '$($endpoint.Description)'."
        $status = 'Updated'
    }
    else {
        $status = 'WhatIf'
    }
    $results.Add((New-ResultRecord -Name "$name description" -Type ComputerDescription -OU $location -Status $status))

    # Membership of PSBar-Endpoints. The sAMAccountName of a computer ends with $.
    $group    = Find-LabADObject -Type Group -Identity 'PSBar-Endpoints'
    $isMember = $false
    if ($group) {
        $members  = @(Get-ADGroupMember -Identity $group -ErrorAction Stop)
        $isMember = (@($members | Where-Object { $_.SamAccountName -eq "$name`$" }).Count -gt 0)
    }
    if ($isMember) {
        Write-Information "[skip]   $name is already a member of PSBar-Endpoints."
        $status = 'Skipped'
    }
    elseif ($PSCmdlet.ShouldProcess('PSBar-Endpoints', "Add member $name")) {
        try {
            Add-ADGroupMember -Identity 'PSBar-Endpoints' -Members $computer -ErrorAction Stop
        }
        catch {
            throw "Could not add $name to PSBar-Endpoints: $($_.Exception.Message)"
        }
        Write-Information "[create] $name added to PSBar-Endpoints."
        $status = 'Created'
    }
    else {
        $status = 'WhatIf'
    }
    $results.Add((New-ResultRecord -Name "$name -> PSBar-Endpoints" -Type GroupMembership -OU $ouPaths.Groups -Status $status))
}

# --- Overview -----------------------------------------------------------------------
$results
