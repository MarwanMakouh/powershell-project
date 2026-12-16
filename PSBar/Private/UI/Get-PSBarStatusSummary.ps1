function Get-PSBarStatusSummary {
    <#
    .SYNOPSIS
        Returns the figures of the summary bar of the tab Status.

    .DESCRIPTION
        A pure function, with its own tests. From the results of
        Test-PSBarEndpoint: the number of hosts, and how many of them are
        Healthy, Warning and Unreachable (case-insensitive). A host with
        another status only counts in Hosts. Every value is text, ready for
        a label.

    .PARAMETER Result
        The PSBar.EndpointStatus objects of Test-PSBarEndpoint.

    .EXAMPLE
        Get-PSBarStatusSummary -Result $results

    .EXAMPLE
        (Get-PSBarStatusSummary -Result @()).Hosts

        Returns '0'.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]]$Result
    )

    $counts = @{ Healthy = 0; Warning = 0; Unreachable = 0 }
    foreach ($item in @($Result)) {
        $status = [string]$item.Status
        foreach ($key in @($counts.Keys)) {
            if ($status -ieq $key) { $counts[$key]++ }
        }
    }
    [ordered]@{
        Hosts       = [string]@($Result).Count
        Healthy     = [string]$counts['Healthy']
        Warning     = [string]$counts['Warning']
        Unreachable = [string]$counts['Unreachable']
    }
}
