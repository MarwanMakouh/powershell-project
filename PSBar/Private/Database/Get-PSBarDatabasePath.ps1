function Get-PSBarDatabasePath {
    <#
    .SYNOPSIS
        Returns the path of the PSBar database from the configuration.

    .DESCRIPTION
        The database is the file psbar.db in DataPath from the configuration.

    .EXAMPLE
        Get-PSBarDatabasePath

        Returns for example 'C:\ProgramData\PSBar\data\psbar.db'.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param ()

    $config = Get-PSBarConfig -ErrorAction Stop
    return (Join-Path -Path $config.DataPath -ChildPath 'psbar.db')
}
