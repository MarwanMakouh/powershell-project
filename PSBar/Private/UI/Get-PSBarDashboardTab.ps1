function Get-PSBarDashboardTab {
    <#
    .SYNOPSIS
        Returns the tabs of the dashboard that a user may see on this host.

    .DESCRIPTION
        A pure function: the same input always gives the same output, and it
        reads or changes nothing else. So the rules below have their own
        tests, without a window.

          Tab        Title      Shown when
          Count      Tellen     HostRole Endpoint and the Teller role
          Stock      Voorraad   HostRole Endpoint and the Teller role, or
                                HostRole Central and the Manager role
          Order      Bestellen  HostRole Central and the Manager role
          Status     Status     HostRole Central and the Admin role

        The roles are hierarchical (see Test-PSBarPermission): give every
        role the user has, so an Admin is also given as Manager and Teller.
        The order of the output is the order of the tabs.

        Returns one PSBar.DashboardTab object per tab with Name, Title and
        Builder (the private function that builds the tab page).

    .PARAMETER HostRole
        The HostRole of the configuration: Central or Endpoint.

    .PARAMETER Role
        The roles the user has: Teller, Manager and/or Admin. Empty: no role.

    .EXAMPLE
        Get-PSBarDashboardTab -HostRole Central -Role Teller, Manager

        Returns the tabs Voorraad and Bestellen.
    #>
    [CmdletBinding()]
    [OutputType('PSBar.DashboardTab')]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateSet('Central', 'Endpoint')]
        [string]$HostRole,

        [AllowEmptyCollection()]
        [ValidateSet('Teller', 'Manager', 'Admin')]
        [string[]]$Role = @()
    )

    $isEndpoint = ($HostRole -eq 'Endpoint')
    $isCentral  = ($HostRole -eq 'Central')
    $tabs = @(
        @{ Name = 'Count';  Title = 'Tellen';    Builder = 'New-PSBarUiCountTab';  Shown = ($isEndpoint -and ($Role -contains 'Teller')) }
        @{ Name = 'Stock';  Title = 'Voorraad';  Builder = 'New-PSBarUiStockTab';  Shown = (($isEndpoint -and ($Role -contains 'Teller')) -or ($isCentral -and ($Role -contains 'Manager'))) }
        @{ Name = 'Order';  Title = 'Bestellen'; Builder = 'New-PSBarUiOrderTab';  Shown = ($isCentral -and ($Role -contains 'Manager')) }
        @{ Name = 'Status'; Title = 'Status';    Builder = 'New-PSBarUiStatusTab'; Shown = ($isCentral -and ($Role -contains 'Admin')) }
    )
    foreach ($tab in $tabs) {
        if ($tab.Shown) {
            [PSCustomObject]@{
                PSTypeName = 'PSBar.DashboardTab'
                Name       = $tab.Name
                Title      = $tab.Title
                Builder    = $tab.Builder
            }
        }
    }
}
