function Import-PSBarStockGrid {
    <#
    .SYNOPSIS
        Reads the stock for the tab Voorraad and shows it.

    .DESCRIPTION
        Calls Get-PSBarStock (on the central host for every location) in the
        background (Invoke-PSBarUiBackground), keeps the lines in the state
        of the tab, gives the filter buttons the locations that were found,
        and shows the table with Show-PSBarStockGrid. The warning of
        Get-PSBarStock about products that were never counted is not shown:
        those lines are grey in the table. An error is shown with
        Show-PSBarUiError.

        The first time a grey skeleton stands in for the table while it
        reads (Set-PSBarUiLoading); a later Vernieuwen keeps the table in
        view and only greys out the buttons.

    .PARAMETER State
        The hashtable of the tab Voorraad (see New-PSBarStockTab).

    .EXAMPLE
        Import-PSBarStockGrid -State $page.Tag
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [hashtable]$State
    )

    if ($null -ne $State['Loading']) { Set-PSBarUiLoading -Target $State.Loading -Loading $true -KeepData:(@($State.Lines).Count -gt 0) }
    Set-PSBarUiLastAction -Form $State.Form -Text 'Bezig met de voorraad ophalen...'

    Invoke-PSBarUiBackground -Context $State -ScriptBlock {
        Get-PSBarStock -ErrorAction Stop -WarningAction SilentlyContinue
    } -OnComplete {
        param ($Result, $ErrorRecord, $Context)
        if ($null -ne $Context['Loading']) { Set-PSBarUiLoading -Target $Context.Loading -Loading $false }
        if ($null -ne $ErrorRecord) {
            Show-PSBarUiError -ErrorRecord $ErrorRecord -Action 'De voorraad ophalen' -Form $Context.Form
            return
        }
        $Context.Lines = @($Result | Where-Object { $null -ne $_ } | Sort-Object -Property Location, Category, Product)
        if ($null -ne $Context['LocationFilter']) {
            Set-PSBarUiSegmentOption -Segment $Context.LocationFilter -Option @(Get-PSBarUiFilterOption -Value @($Context.Lines | ForEach-Object { [string]$_.Location }))
        }
        Show-PSBarStockGrid -State $Context
        Set-PSBarUiLastAction -Form $Context.Form -Text "Voorraad vernieuwd ($($Context.Lines.Count) regel(s))"
    }
}
