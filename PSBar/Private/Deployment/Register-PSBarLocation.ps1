function Register-PSBarLocation {
    <#
    .SYNOPSIS
        Makes sure the central database has a Location row for a host.

    .DESCRIPTION
        Helper of Install-PSBar, on the central host. Looks for the Location
        row of the host by HostName (case-insensitive, as the unique index of
        migration 002):
          - found: its Id is kept, so a host that is installed again keeps
            the same LocationId. When the name differs from LocationName, or
            the location was inactive, the row is updated.
          - not found: a row is added with a new GUID.

        Returns the Id as a [guid]. The caller asks for confirmation
        (ShouldProcess) before calling this helper.

    .PARAMETER HostName
        Computer name of the endpoint, as in Endpoints in the configuration.

    .PARAMETER LocationName
        Name of the bar location, as in Endpoints in the configuration.

    .EXAMPLE
        $locationId = Register-PSBarLocation -HostName 'PSBAR-CAFE' -LocationName 'Cafetaria'

        Returns the Id of the location of PSBAR-CAFE, and adds it when needed.
    #>
    [CmdletBinding()]
    [OutputType([guid])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$HostName,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$LocationName
    )

    $existing = @(Invoke-PSBarQuery -Query 'SELECT Id, Name, Active FROM Location WHERE HostName = @HostName COLLATE NOCASE;' `
                                    -SqlParameters @{ HostName = $HostName } -As Rows -ErrorAction Stop)

    if ($existing.Count -gt 0) {
        $row = $existing[0]
        if (([string]$row.Name -cne $LocationName) -or ([int]$row.Active -ne 1)) {
            $null = Invoke-PSBarQuery -Query 'UPDATE Location SET Name = @Name, Active = 1 WHERE Id = @Id;' `
                                      -SqlParameters @{ Name = $LocationName; Id = [string]$row.Id } -As NonQuery -ErrorAction Stop
            Write-PSBarLog -Message "Updated location of $HostName ($($row.Id)): name '$($row.Name)' -> '$LocationName', active." -Level Info
        }
        return [guid][string]$row.Id
    }

    $locationId = [guid]::NewGuid()
    $null = Invoke-PSBarQuery -Query 'INSERT INTO Location (Id, Name, HostName, Active) VALUES (@Id, @Name, @HostName, 1);' `
                              -SqlParameters @{ Id = $locationId.ToString(); Name = $LocationName; HostName = $HostName } -As NonQuery -ErrorAction Stop
    Write-PSBarLog -Message "Added location '$LocationName' for $HostName ($locationId)." -Level Info
    return $locationId
}
