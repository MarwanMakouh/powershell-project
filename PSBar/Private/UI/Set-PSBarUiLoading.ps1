function Set-PSBarUiLoading {
    <#
    .SYNOPSIS
        Switches a tab of the dashboard between loading (skeleton, grey buttons) and showing its data.

    .DESCRIPTION
        -Target is a hashtable of the tab with the parts that change:

          Data      the table or list with the data
          Skeleton  the placeholder of New-PSBarUiSkeleton, in the same place
          Summary   the summary bar (New-PSBarUiSummaryBar). Optional
          Buttons   the panel with the buttons and filters. Optional

        Loading, the first time (no data shown yet):
          - the skeleton replaces the data, and in the summary bar small
            grey bars replace the figures
          - the buttons are disabled (grey)
          - a timer of 60 ms moves the shine over the bars
            (Write-PSBarUiShimmer)

        Loading again with -KeepData (a refresh, the automatic refresh of
        Status): the data stays visible and only the buttons are disabled,
        so the window does not flash every minute.

        Done (-Loading:$false): the timer stops, the skeleton hides and the
        data, the figures and the buttons return.

    .PARAMETER Target
        The hashtable with Data, Skeleton, Summary and Buttons.

    .PARAMETER Loading
        $true while the data loads, $false when it is there.

    .PARAMETER KeepData
        Keep the data visible while it loads again.

    .EXAMPLE
        Set-PSBarUiLoading -Target $State.Loading -Loading $true

    .EXAMPLE
        Set-PSBarUiLoading -Target $State.Loading -Loading $false
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Only changes what the window shows; nothing outside the process changes.')]
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [hashtable]$Target,

        [Parameter(Mandatory = $true)]
        [bool]$Loading,

        [switch]$KeepData
    )

    $skeleton = $Target['Skeleton']
    $summary  = $Target['Summary']
    if ($null -ne $Target['Buttons']) { $Target['Buttons'].Enabled = -not $Loading }

    $showSkeleton = $Loading -and -not $KeepData
    if ($null -ne $skeleton) {
        if ($null -ne $Target['Data']) { $Target['Data'].Visible = -not $showSkeleton }
        $skeleton.Visible = $showSkeleton
    }

    # The figures of the summary bar: a small grey bar instead of the number.
    $panels = New-Object -TypeName 'System.Collections.Generic.List[object]'
    if ($null -ne $skeleton) { $panels.Add($skeleton) }
    if ($null -ne $summary) {
        foreach ($bar in @($summary.Controls.Find('SummaryBar', $true))) {
            foreach ($cell in $bar.Controls) {
                foreach ($child in $cell.Controls) {
                    if ($child.Name -like 'SummarySkeleton*') {
                        $child.Visible = $showSkeleton
                        if ($null -ne $skeleton) { $child.Tag['Shimmer'] = $skeleton.Tag['Shimmer'] }
                        $panels.Add($child)
                    }
                    elseif (($child -is [System.Windows.Forms.Label]) -and ($child.Name -like 'Summary*') -and ($child.Name -notlike 'SummaryLabel*')) {
                        $child.Visible = -not $showSkeleton
                    }
                }
            }
        }
    }

    if ($null -eq $skeleton) { return }
    $timer = $skeleton.Tag['Timer']
    if ($showSkeleton) {
        if ($null -eq $timer) {
            $timer = New-Object -TypeName System.Windows.Forms.Timer
            $timer.Interval = 60
            $skeleton.Tag['Timer'] = $timer
            $timer.Add_Tick({
                    param ($source)
                    $shimmer = $source.Tag.Shimmer
                    $shimmer.Phase = [int]$shimmer.Phase + 24
                    if ($shimmer.Phase -gt ($source.Tag.Width + 220)) { $shimmer.Phase = -220 }
                    foreach ($panel in $source.Tag.Panels) {
                        if ($panel.Visible) { $panel.Invalidate() }
                    }
                })
        }
        $timer.Tag = @{ Shimmer = $skeleton.Tag['Shimmer']; Panels = $panels.ToArray(); Width = [Math]::Max(400, $skeleton.Width) }
        $timer.Start()
    }
    elseif ($null -ne $timer) {
        $timer.Stop()
        $timer.Dispose()
        $skeleton.Tag['Timer'] = $null
    }
}
