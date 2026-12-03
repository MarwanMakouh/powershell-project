function Get-PSBarSecretPath {
    <#
    .SYNOPSIS
        Returns the path of the secrets folder, or of one credential file in it.

    .DESCRIPTION
        The secrets folder is $env:ProgramData\PSBar\secrets. A credential
        named <Name> is stored there as <Name>.cred.xml. One place for the
        path, used by Save-PSBarCredential and Get-PSBarCredential.

        The name may only contain letters, digits, dot, dash and underscore
        (1 to 64 characters), so it can never point outside the folder.

    .PARAMETER Name
        Name of the credential. Omitted: the path of the folder.

    .EXAMPLE
        Get-PSBarSecretPath -Name 'smtp'

        Returns C:\ProgramData\PSBar\secrets\smtp.cred.xml.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$')]
        [string]$Name
    )

    $folder = Join-Path -Path $env:ProgramData -ChildPath 'PSBar\secrets'
    if (-not $PSBoundParameters.ContainsKey('Name')) { return $folder }
    Join-Path -Path $folder -ChildPath "$Name.cred.xml"
}
