function Save-PSBarCredential {
    <#
    .SYNOPSIS
        Stores a credential that PSBar needs, encrypted for the current user.

    .DESCRIPTION
        Stores a user name and password that PSBar itself needs, for example
        the account of an SMTP server with authentication (see
        Mail.CredentialName in the configuration). The file is
        $env:ProgramData\PSBar\secrets\<Name>.cred.xml.

        Export-Clixml stores the password encrypted with DPAPI (the Windows
        Data Protection API), with a key that belongs to the CURRENT USER on
        THIS COMPUTER. Only that same user, on this same computer, can read
        it again. So run this command as the account that will read the
        credential later: for the nightly run that is the service account
        (for example BAR\svc-psbar), not your own account. See the second
        example: a PowerShell window started as the service account.

        The secrets folder gets its own permissions: only SYSTEM,
        Administrators and the ServiceAccount of the configuration. Other
        users cannot even see the files. Securing the folder needs an
        administrator (or the account that made the folder).
        Initialize-PSBarCentral does it on the central host, so after that
        the service account can save its own credential there.

        An existing credential with the same name is only replaced with
        -Force. Supports -WhatIf and -Confirm.

        Returns the FileInfo of the stored file.

    .PARAMETER Name
        Name of the credential: letters, digits, dot, dash and underscore,
        for example 'smtp'.

    .PARAMETER Credential
        The user name and password to store, for example from Get-Credential.

    .PARAMETER Force
        Replace an existing credential with the same name.

    .EXAMPLE
        Save-PSBarCredential -Name 'smtp' -Credential (Get-Credential -Message 'SMTP account')

        Stores the SMTP account for the current user. Only useful when the
        current user is also the one that sends the mails.

    .EXAMPLE
        # After Initialize-PSBarCentral (which secured the secrets folder),
        # start PowerShell as the service account and store the credential there:
        Start-Process -FilePath powershell.exe -Credential (Get-Credential -UserName 'BAR\svc-psbar' -Message 'Password of svc-psbar') `
            -LoadUserProfile -ArgumentList '-NoExit', '-Command', "Import-Module PSBar; Save-PSBarCredential -Name 'smtp' -Credential (Get-Credential -Message 'SMTP account')"

        The second window runs as BAR\svc-psbar, so the file is encrypted for
        svc-psbar and the nightly run (which runs as svc-psbar) can read it.
        -LoadUserProfile is needed: DPAPI keeps its keys in the profile.

    .NOTES
        Role:     None is checked: the permissions of the secrets folder
                  decide who may write there.
        Runs on:  The computer of the account that reads the credential
                  (the central host for the mail of the nightly run).
        Changes:  One file in $env:ProgramData\PSBar\secrets.

        The file cannot be used by another user or on another computer:
        DPAPI ties it to both. After a password change, save it again with
        -Force.

    .LINK
        about_PSBar
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([System.IO.FileInfo])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$')]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [pscredential]$Credential,

        [switch]$Force
    )

    $folder = Get-PSBarSecretPath
    $file   = Get-PSBarSecretPath -Name $Name
    $serviceAccount = $null
    try {
        $serviceAccount = [string](Get-PSBarConfig -ErrorAction Stop).ServiceAccount
    }
    catch {
        Write-Verbose "No configuration could be read ($($_.Exception.Message)); the folder is limited to SYSTEM and Administrators."
    }
    if ([string]::IsNullOrWhiteSpace($serviceAccount)) {
        Write-Warning 'The configuration has no ServiceAccount: only SYSTEM and Administrators get access to the secrets folder.'
    }

    if ((Test-Path -LiteralPath $file -PathType Leaf) -and -not $Force) {
        throw "A credential named '$Name' exists already ($file). Use -Force to replace it."
    }

    # --- The folder, with its own permissions, before anything is written in it ---
    if (-not (Test-Path -LiteralPath $folder -PathType Container)) {
        if (-not $PSCmdlet.ShouldProcess($folder, 'Create the secrets folder')) { return }
        try {
            $null = New-Item -Path $folder -ItemType Directory -Force -Confirm:$false -ErrorAction Stop
        }
        catch {
            throw "Could not create the secrets folder ${folder}: $($_.Exception.Message)"
        }
    }
    # A credential is never written in a folder that others can read.
    $null = Set-PSBarSecretFolderPermission -Path $folder -ServiceAccount $serviceAccount -ErrorAction Stop

    $user = '{0}\{1}' -f [Environment]::UserDomainName, [Environment]::UserName
    if (-not $PSCmdlet.ShouldProcess($file, "Store credential '$Name' ($($Credential.UserName)), readable only by $user on $env:COMPUTERNAME")) { return }
    try {
        $Credential | Export-Clixml -LiteralPath $file -Force -ErrorAction Stop
    }
    catch {
        throw "Could not store the credential '$Name' in ${file}: $($_.Exception.Message)"
    }

    # Never the password in the log, only who stored what.
    Write-PSBarLog -Message "Stored credential '$Name' ($($Credential.UserName)) for $user in $file." -Level Info
    Get-Item -LiteralPath $file
}
