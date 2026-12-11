function Get-PSBarEndpointList {
    <#
    .SYNOPSIS
        Returns the bar locations that the central host manages, from the
        configuration or from an AD group.

    .DESCRIPTION
        One place for the list of bar locations (version 1.2.0). Every
        command that used Endpoints of the configuration now asks this
        function. EndpointSource in the configuration says where the list
        comes from:

          Config   (default) Endpoints in the configuration file, as before
          ADGroup  the computer objects in the AD group EndpointGroup, also
                   through nested groups. LocationName comes from the
                   description of the computer object; an empty description
                   gives the computer name. Endpoints in the file is not
                   used then.

        With ADGroup a new bar location only needs to be added to the group:
        no configuration file has to change on the central host.

        AD is searched with [adsisearcher] (Find-PSBarDirectoryEntry), not
        with the ActiveDirectory module, so the central host needs no RSAT.
        The group name is checked against a strict pattern, and every value
        in an LDAP filter is escaped (RFC 4515).

        Returns one PSBar.Endpoint object per bar location with HostName,
        LocationName and Source ('Config' or 'ADGroup'), sorted by HostName
        for ADGroup and in the order of the file for Config.

    .PARAMETER Config
        The configuration. Default: Get-PSBarConfig. Pass the central
        configuration as read from the file when the caller works with that
        one (Install-PSBar).

    .EXAMPLE
        Get-PSBarEndpointList | Format-Table HostName, LocationName, Source

        Shows the bar locations of the central host.
    #>
    [CmdletBinding()]
    [OutputType('PSBar.Endpoint')]
    param (
        [ValidateNotNull()]
        [hashtable]$Config
    )

    if (-not $PSBoundParameters.ContainsKey('Config')) { $Config = Get-PSBarConfig -ErrorAction Stop }
    $defaults = Get-PSBarConfigDefault
    $source = [string]$Config.EndpointSource
    if ([string]::IsNullOrWhiteSpace($source)) { $source = $defaults.EndpointSource }

    if ($source -eq 'Config') {
        foreach ($endpoint in @($Config.Endpoints)) {
            if ($null -eq $endpoint) { continue }
            [PSCustomObject]@{
                PSTypeName   = 'PSBar.Endpoint'
                HostName     = [string]$endpoint.HostName
                LocationName = [string]$endpoint.LocationName
                Source       = 'Config'
            }
        }
        return
    }
    if ($source -ne 'ADGroup') {
        throw "EndpointSource must be 'Config' or 'ADGroup', not '$source'."
    }

    $group = [string]$Config.EndpointGroup
    if ([string]::IsNullOrWhiteSpace($group)) { $group = $defaults.EndpointGroup }
    # The same pattern as Test-PSBarConfig: the name goes into an LDAP filter.
    if ($group -notmatch '^[A-Za-z0-9][A-Za-z0-9 ._-]{0,63}$') {
        throw "EndpointGroup '$group' is not a valid name of an AD group."
    }

    # RFC 4515: in an LDAP filter, \ * ( ) and NUL are written as \5c \2a \28 \29 \00.
    $escape = {
        param ($Value)
        ([string]$Value).Replace('\', '\5c').Replace('*', '\2a').Replace('(', '\28').Replace(')', '\29').Replace([string][char]0, '\00')
    }

    $found = @(Find-PSBarDirectoryEntry -Filter "(&(objectCategory=group)(sAMAccountName=$(& $escape $group)))" -Property distinguishedName -ErrorAction Stop)
    if ($found.Count -eq 0) {
        throw "The AD group '$group' (EndpointGroup in the configuration) was not found."
    }
    $groupDn = [string]$found[0].distinguishedName

    # 1.2.840.113556.1.4.1941 (LDAP_MATCHING_RULE_IN_CHAIN): members of nested groups count too.
    $computers = @(Find-PSBarDirectoryEntry -Filter "(&(objectCategory=computer)(memberOf:1.2.840.113556.1.4.1941:=$(& $escape $groupDn)))" `
                                            -Property name, description -ErrorAction Stop)
    if ($computers.Count -eq 0) {
        Write-Warning "The AD group '$group' (EndpointGroup in the configuration) has no computers."
        return
    }

    foreach ($computer in @($computers | Sort-Object -Property name)) {
        $locationName = ([string]$computer.description).Trim()
        if ([string]::IsNullOrWhiteSpace($locationName)) { $locationName = [string]$computer.name }
        [PSCustomObject]@{
            PSTypeName   = 'PSBar.Endpoint'
            HostName     = [string]$computer.name
            LocationName = $locationName
            Source       = 'ADGroup'
        }
    }
}
