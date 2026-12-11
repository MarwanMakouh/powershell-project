function Get-PSBarEventLogSourceResource {
    <#
    .SYNOPSIS
        Desired state resource EventLogSource: the event source of PSBar
        exists in the Application log of the bar location.

    .DESCRIPTION
        Severity Warning: without the source PSBar still works and still
        writes its log file, but warnings and errors do not reach the event
        log.

          Get   checks the registry key of the source under
                HKLM:\SYSTEM\CurrentControlSet\Services\EventLog\Application.
                That is where Windows keeps an event source, and it can be
                read without searching every event log.
          Test  the source of the desired state exists in Application.
          Set   imports the installed PSBar on the bar location and runs
                Register-PSBarEventSource for that source, as Install-PSBar
                does.

        See Get-PSBarDesiredStateResource for the contract.

    .EXAMPLE
        $resource = Get-PSBarEventLogSourceResource
        Invoke-Command -ComputerName PSBAR-CAFE -ScriptBlock $resource.Set -ArgumentList $desired

        Registers the event source on the cafetaria.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param ()

    @{
        Name      = 'EventLogSource'
        Severity  = 'Warning'
        SetRunsOn = 'Host'

        Get       = {
            param ($Desired)
            $source = [string]$Desired.EventLogSource
            $key = "HKLM:\SYSTEM\CurrentControlSet\Services\EventLog\Application\$source"
            New-Object -TypeName PSObject -Property @{
                Source = $source
                Exists = (Test-Path -Path $key)
            }
        }

        Test      = {
            param ($Desired, $Actual)
            ([bool]$Actual.Exists) -and ([string]$Actual.Source -eq [string]$Desired.EventLogSource)
        }

        Set       = {
            param ($Desired)
            $module = Import-Module -Name PSBar -PassThru -ErrorAction Stop
            $null = & $module { param ($source) Register-PSBarEventSource -Source $source -ErrorAction Stop } $Desired.EventLogSource
        }

        Report    = {
            param ($Desired, $Actual)
            $found = 'unknown'
            if ($null -ne $Actual) {
                if ($Actual.Exists) { $found = 'present' } else { $found = 'missing' }
            }
            @{ Expected = "event source $($Desired.EventLogSource) in the Application log"; Actual = $found }
        }
    }
}
