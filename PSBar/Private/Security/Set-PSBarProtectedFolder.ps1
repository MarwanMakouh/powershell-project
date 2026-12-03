function Set-PSBarProtectedFolder {
    <#
    .SYNOPSIS
        Gives a folder its own permissions: exactly the given rules, nothing inherited.

    .DESCRIPTION
        Stops the inheritance from the parent folder (without keeping copies
        of the inherited rules), removes every other rule and sets exactly the
        given Allow rules, each for the folder, its subfolders and its files.

        Used for folders where other users must not write or read: the
        secrets folder (credentials) and the bin folder (the script that the
        scheduled tasks run, also as SYSTEM).

        Idempotent: when the folder already has exactly these rules and no
        inheritance, nothing is written. Changing permissions needs an
        administrator or the owner of the folder. Supports -WhatIf.

        Returns $true when the permissions were changed, $false when they were
        correct already (or under -WhatIf).

    .PARAMETER Path
        The folder.

    .PARAMETER Rule
        The rules, as an ordered dictionary: SID (text) -> FileSystemRights,
        for example [ordered]@{ 'S-1-5-18' = 'FullControl' }.

    .EXAMPLE
        Set-PSBarProtectedFolder -Path 'C:\ProgramData\PSBar\bin' -Rule ([ordered]@{ 'S-1-5-18' = 'FullControl'; 'S-1-5-32-544' = 'FullControl'; 'S-1-5-32-545' = 'ReadAndExecute' })
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [System.Collections.IDictionary]$Rule
    )

    $wanted = [ordered]@{}
    foreach ($key in $Rule.Keys) {
        $wanted[[string]$key] = [System.Security.AccessControl.FileSystemRights]$Rule[$key]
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
        foreach ($existing in $rules) {
            $sidValue = $existing.IdentityReference.Value
            if (-not $wanted.Contains($sidValue) -or $existing.IsInherited -or
                ($existing.AccessControlType -ne [System.Security.AccessControl.AccessControlType]::Allow) -or
                (($existing.FileSystemRights -band $wanted[$sidValue]) -ne $wanted[$sidValue]) -or
                (($existing.InheritanceFlags -band $inheritance) -ne $inheritance)) {
                $correct = $false
                break
            }
        }
    }
    if ($correct) {
        Write-Verbose "The permissions of $Path are correct already."
        return $false
    }

    if (-not $PSCmdlet.ShouldProcess($Path, "Set the permissions to: $(($wanted.Keys | ForEach-Object { "$_ $($wanted[$_])" }) -join ', ')")) {
        return $false
    }

    # No inheritance from the parent, and do not keep copies of the inherited rules.
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($existing in @($acl.GetAccessRules($true, $false, [System.Security.Principal.SecurityIdentifier]))) {
        $null = $acl.RemoveAccessRule($existing)
    }
    foreach ($sidValue in $wanted.Keys) {
        $acl.AddAccessRule((New-Object -TypeName System.Security.AccessControl.FileSystemAccessRule -ArgumentList @(
                    (New-Object -TypeName System.Security.Principal.SecurityIdentifier -ArgumentList $sidValue), $wanted[$sidValue],
                    $inheritance, [System.Security.AccessControl.PropagationFlags]::None, [System.Security.AccessControl.AccessControlType]::Allow)))
    }
    try {
        Set-Acl -LiteralPath $Path -AclObject $acl -ErrorAction Stop
    }
    catch {
        throw "Could not set the permissions of ${Path}: $($_.Exception.Message)"
    }
    Write-PSBarLog -Message "Set the permissions of $Path to: $(($wanted.Keys | ForEach-Object { "$_ $($wanted[$_])" }) -join ', ')." -Level Info
    $true
}
