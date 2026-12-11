function Find-PSBarDirectoryEntry {
    <#
    .SYNOPSIS
        Searches Active Directory with [adsisearcher] and returns the asked
        properties of every entry found.

    .DESCRIPTION
        A small wrapper around System.DirectoryServices.DirectorySearcher
        ([adsisearcher]), so the rest of PSBar never calls it directly and
        the unit tests can mock this function instead of a domain.

        Searches the domain of this computer with the LDAP filter, in pages
        of 1000 entries, and returns per entry one object with exactly the
        properties in -Property: the first value as text, or $null when the
        entry has no value for it.

        [adsisearcher] is part of .NET on Windows, so it needs no RSAT and no
        ActiveDirectory module on the central host. The caller builds the
        filter and escapes every value in it.

    .PARAMETER Filter
        The LDAP filter, for example (&(objectCategory=group)(sAMAccountName=PSBar-Endpoints)).

    .PARAMETER Property
        The LDAP attributes to return, for example name and description.

    .EXAMPLE
        Find-PSBarDirectoryEntry -Filter '(&(objectCategory=computer)(name=PSBAR-CAFE))' -Property name, description

        Returns the name and the description of the computer PSBAR-CAFE.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Filter,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string[]]$Property
    )

    try {
        $searcher = [adsisearcher]$Filter
        $searcher.PageSize = 1000
        foreach ($name in $Property) { $null = $searcher.PropertiesToLoad.Add($name.ToLowerInvariant()) }
        $results = $searcher.FindAll()
    }
    catch {
        throw "The search in Active Directory failed ($Filter): $($_.Exception.Message)"
    }

    try {
        foreach ($result in $results) {
            $entry = [ordered]@{}
            foreach ($name in $Property) {
                # The keys of Properties are in lower case.
                $values = $result.Properties[$name.ToLowerInvariant()]
                if (($null -ne $values) -and ($values.Count -gt 0)) { $entry[$name] = [string]$values[0] } else { $entry[$name] = $null }
            }
            [PSCustomObject]$entry
        }
    }
    finally {
        # FindAll keeps unmanaged resources until it is disposed.
        $results.Dispose()
    }
}
