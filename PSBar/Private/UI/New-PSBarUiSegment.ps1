function New-PSBarUiSegment {
    <#
    .SYNOPSIS
        Makes a row of filter buttons of which exactly one is chosen, for example Alle, Frisdrank, Water.

    .DESCRIPTION
        A modern replacement for a drop-down list or a check box when there
        are only a few choices: every choice is a flat button next to the
        others, and the chosen one is dark with white letters
        (SegmentActive). One click is enough to filter, and you see at
        once what is filtered.

        The row is a FlowLayoutPanel named -Name; its Tag holds:

          Selected   the chosen text
          OnChange   the script block that runs after a click on another
                     choice, with -Context as its only argument
          Context    for example the hashtable of the tab

        Set-PSBarUiSegmentOption replaces the choices (the locations come
        only after loading), Select-PSBarUiSegment chooses one.

    .PARAMETER Name
        The name of the row, for example 'StockLocation'.

    .PARAMETER Option
        The choices, in order. The first one is chosen at the start, unless
        -Selected says otherwise.

    .PARAMETER Selected
        The choice to start with. Optional.

    .PARAMETER OnChange
        Runs after the user chose another option: & $OnChange $Context.

    .PARAMETER Context
        Given to -OnChange. Optional.

    .EXAMPLE
        $segment = New-PSBarUiSegment -Name 'StatusFilter' -Option 'Alle', 'Problemen' -OnChange { param ($state) Show-PSBarStatusList -State $state } -Context $state
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Only creates controls in memory; nothing outside the process changes.')]
    [CmdletBinding()]
    [OutputType([System.Object])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string[]]$Option,

        [string]$Selected,

        [scriptblock]$OnChange,

        [object]$Context
    )

    $segment = New-Object -TypeName System.Windows.Forms.FlowLayoutPanel
    $segment.Name         = $Name
    $segment.AutoSize     = $true
    $segment.WrapContents = $true
    $segment.Margin       = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 12, 0, 0, 0
    $segment.Tag = @{
        Selected = $Option[0]
        OnChange = $OnChange
        Context  = $Context
    }
    Set-PSBarUiSegmentOption -Segment $segment -Option $Option
    if (-not [string]::IsNullOrEmpty($Selected)) { Select-PSBarUiSegment -Segment $segment -Value $Selected -Silent }
    $segment
}
