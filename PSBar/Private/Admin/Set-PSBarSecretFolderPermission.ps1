function Set-PSBarSecretFolderPermission {
    <#
    .SYNOPSIS
        Limits the secrets folder to SYSTEM, Administrators and the service account.

    .DESCRIPTION
        Gives the folder its own permissions, without inheriting from
        $env:ProgramData\PSBar (where every user may read):

          SYSTEM          Full control
          Administrators  Full control
          ServiceAccount  Modify (when given): it must be able to write its
                          own credential file, and read it later

        Every rule applies to the folder, its subfolders and its files. All
        other rules are removed.

        Idempotent: when the folder already has exactly these rules and no
        inheritance, nothing is written. Changing the permissions needs the
        right to do so: an administrator, or the owner of the folder (the
        account that made it). Supports -WhatIf.

        Returns $true when the permissions were changed, $false when they were
        correct already.

    .PARAMETER Path
        The secrets folder.

    .PARAMETER ServiceAccount
        The service account, as DOMAIN\name. Omitted: only SYSTEM and
        Administrators.

    .EXAMPLE
        Set-PSBarSecretFolderPermission -Path (Get-PSBarSecretPath) -ServiceAccount 'BAR\svc-psbar'
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Path,

        [string]$ServiceAccount
    )

    $fullControl = [System.Security.AccessControl.FileSystemRights]::FullControl
    $modify      = [System.Security.AccessControl.FileSystemRights]::Modify
    $wanted = [ordered]@{
        'S-1-5-18'     = $fullControl   # SYSTEM
        'S-1-5-32-544' = $fullControl   # Administrators
    }
    if (-not [string]::IsNullOrWhiteSpace($ServiceAccount)) {
        try {
            $sid = (New-Object -TypeName System.Security.Principal.NTAccount -ArgumentList $ServiceAccount).Translate([System.Security.Principal.SecurityIdentifier]).Value
        }
        catch {
            throw "The service account '$ServiceAccount' was not found, so the secrets folder was not secured: $($_.Exception.Message)"
        }
        $wanted[$sid] = $modify
    }

    try {
        $acl = Get-Acl -LiteralPath $Path -ErrorAction Stop
    }
    catch {
        throw "Could not read the permissions of ${Path}: $($_.Exception.Message)"
    }

    # --- Already right? No inheritance, and exactly the wanted rules ---
    $inheritance = [System.Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit'
    $rules = @($acl.GetAccessRules($true, $true, [System.Security.Principal.SecurityIdentifier]))
    $correct = $acl.AreAccessRulesProtected -and ($rules.Count -eq $wanted.Count)
    if ($correct) {
        foreach ($rule in $rules) {
            $sidValue = $rule.IdentityReference.Value
            if (-not $wanted.Contains($sidValue) -or $rule.IsInherited -or
                ($rule.AccessControlType -ne [System.Security.AccessControl.AccessControlType]::Allow) -or
                (($rule.FileSystemRights -band $wanted[$sidValue]) -ne $wanted[$sidValue]) -or
                (($rule.InheritanceFlags -band $inheritance) -ne $inheritance)) {
                $correct = $false
                break
            }
        }
    }
    if ($correct) {
        Write-Verbose "The permissions of $Path are correct already."
        return $false
    }

    if (-not $PSCmdlet.ShouldProcess($Path, "Limit access to SYSTEM, Administrators$(if ($ServiceAccount) { " and $ServiceAccount" })")) {
        return $false
    }

    # No inheritance from the parent, and do not keep copies of the inherited rules.
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($rule in @($acl.GetAccessRules($true, $false, [System.Security.Principal.SecurityIdentifier]))) {
        $null = $acl.RemoveAccessRule($rule)
    }
    foreach ($sidValue in $wanted.Keys) {
        $rule = New-Object -TypeName System.Security.AccessControl.FileSystemAccessRule -ArgumentList @(
            (New-Object -TypeName System.Security.Principal.SecurityIdentifier -ArgumentList $sidValue), $wanted[$sidValue],
            $inheritance, [System.Security.AccessControl.PropagationFlags]::None, [System.Security.AccessControl.AccessControlType]::Allow
        )
        $acl.AddAccessRule($rule)
    }
    try {
        Set-Acl -LiteralPath $Path -AclObject $acl -ErrorAction Stop
    }
    catch {
        throw ("Could not limit the permissions of ${Path}: $($_.Exception.Message) " +
               'Run Save-PSBarCredential once as administrator, so the folder is secured; after that the service account can save its own credential there.')
    }
    Write-PSBarLog -Message "Limited the permissions of $Path to SYSTEM, Administrators$(if ($ServiceAccount) { " and $ServiceAccount" })." -Level Info
    $true
}
