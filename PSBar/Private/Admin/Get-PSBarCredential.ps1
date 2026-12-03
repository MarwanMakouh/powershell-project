function Get-PSBarCredential {
    <#
    .SYNOPSIS
        Reads a credential stored with Save-PSBarCredential.

    .DESCRIPTION
        Reads $env:ProgramData\PSBar\secrets\<Name>.cred.xml with
        Import-Clixml, which decrypts the password with DPAPI. That only
        works for the user who stored it, on the computer where it was
        stored.

        Gives a clear error:
          - when the file does not exist: store it first with
            Save-PSBarCredential, as the account that needs it
          - when it cannot be read or decrypted: it was stored by another
            user or on another computer (or the current user may not read the
            secrets folder); store it again as the current user
          - when the file does not hold a credential

        Returns a PSCredential.

    .PARAMETER Name
        Name of the credential, as given to Save-PSBarCredential.

    .EXAMPLE
        $smtp = Get-PSBarCredential -Name 'smtp'

        Returns the stored SMTP account.
    #>
    [CmdletBinding()]
    [OutputType([pscredential])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$')]
        [string]$Name
    )

    $file = Get-PSBarSecretPath -Name $Name
    $user = '{0}\{1}' -f [Environment]::UserDomainName, [Environment]::UserName

    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
        throw ("No credential named '$Name' was found ($file). Store it with Save-PSBarCredential -Name '$Name', " +
               "as the account that uses it (now: $user).")
    }

    try {
        $credential = Import-Clixml -LiteralPath $file -ErrorAction Stop
    }
    catch {
        throw ("The credential '$Name' cannot be read or decrypted by $user on ${env:COMPUTERNAME}: $($_.Exception.Message) " +
               "It was most likely stored by another user or on another computer: DPAPI only lets the user who stored it " +
               "read it, on the same computer. Store it again with Save-PSBarCredential -Name '$Name' -Force, as $user.")
    }

    if (-not ($credential -is [pscredential])) {
        throw "The file $file does not hold a credential. Store it again with Save-PSBarCredential -Name '$Name' -Force."
    }
    $credential
}
