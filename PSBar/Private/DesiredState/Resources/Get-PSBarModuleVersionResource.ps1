function Get-PSBarModuleVersionResource {
    <#
    .SYNOPSIS
        Desired state resource ModuleVersion: the bar location has the PSBar
        version of the central host.

    .DESCRIPTION
        Severity Critical: with another version the bar location may not
        understand the catalog or the schema of the central host.

          Get   the highest PSBar version in the module folders of the bar
                location (Get-Module -ListAvailable). Older versions stay
                installed on purpose, but Import-Module PSBar takes the
                highest, so that one counts.
          Test  that version equals ModuleVersion of the desired state. An
                older and a newer version are both drift.
          Set   runs on the central host (SetRunsOn Central): the files of
                the module are there. Install-PSBar -Force installs the
                version of the central host, also over a newer one. A host
                that Install-PSBar reports as Failed or NotReady is an error.

        See Get-PSBarDesiredStateResource for the contract.

    .EXAMPLE
        $resource = Get-PSBarModuleVersionResource
        $actual = Invoke-Command -ComputerName PSBAR-CAFE -ScriptBlock $resource.Get -ArgumentList $desired

        Reads the PSBar version of the cafetaria.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param ()

    @{
        Name      = 'ModuleVersion'
        Severity  = 'Critical'
        SetRunsOn = 'Central'

        Get       = {
            param ($Desired)
            # Same parameters for every resource; this Get needs no desired value.
            $null = $Desired
            $installed = @(Get-Module -ListAvailable -Name PSBar | Sort-Object -Property Version -Descending)
            $version = $null
            if ($installed.Count -gt 0) { $version = $installed[0].Version.ToString() }
            New-Object -TypeName PSObject -Property @{
                Version     = $version
                AllVersions = @($installed | ForEach-Object { $_.Version.ToString() })
            }
        }

        Test      = {
            param ($Desired, $Actual)
            ($null -ne $Actual.Version) -and ([string]$Actual.Version -eq [string]$Desired.ModuleVersion)
        }

        Set       = {
            param ($Desired)
            # Install-PSBar reports a host that failed in its result, without an error.
            $result = @(Install-PSBar -ComputerName $Desired.HostName -Force -Confirm:$false -ErrorAction Stop)
            foreach ($item in $result) {
                if (@('Failed', 'NotReady') -contains [string]$item.Status) { throw "Install-PSBar $($item.HostName): $($item.Status). $($item.Message)" }
            }
        }

        Report    = {
            param ($Desired, $Actual)
            $found = 'PSBar not installed'
            if ($null -eq $Actual) { $found = 'unknown' }
            elseif ($Actual.Version) { $found = "PSBar $($Actual.Version)" }
            @{ Expected = "PSBar $($Desired.ModuleVersion)"; Actual = $found }
        }
    }
}
