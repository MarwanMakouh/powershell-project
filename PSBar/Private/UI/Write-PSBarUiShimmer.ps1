function Write-PSBarUiShimmer {
    <#
    .SYNOPSIS
        Draws one grey skeleton bar with the light shine that moves over it while data loads.

    .DESCRIPTION
        Used by the Paint events of the skeletons of the dashboard
        (New-PSBarUiSkeleton, and the small bars in the summary bar). The
        bar is filled with SkeletonBase; then a band of 220 pixels wide,
        that goes from SkeletonBase to SkeletonShine and back, is drawn
        over it at -Phase pixels from the left, clipped to the bar. A timer
        moves -Phase to the right (Set-PSBarUiLoading), so the shine glides
        over every bar.

    .PARAMETER Graphics
        The Graphics of the Paint event.

    .PARAMETER Bounds
        The bar: a System.Drawing.Rectangle.

    .PARAMETER Phase
        Where the middle of the shine is, in pixels from the left of the
        control.

    .PARAMETER Base
        The colour of the bar (SkeletonBase).

    .PARAMETER Shine
        The colour of the shine (SkeletonShine).

    .EXAMPLE
        Write-PSBarUiShimmer -Graphics $paintArgs.Graphics -Bounds $bar -Phase 120 -Base $base -Shine $shine
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$Graphics,

        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$Bounds,

        [Parameter(Mandatory = $true)]
        [int]$Phase,

        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$Base,

        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$Shine
    )

    $baseBrush = [System.Drawing.SolidBrush]::new($Base)
    try { $Graphics.FillRectangle($baseBrush, $Bounds) }
    finally { $baseBrush.Dispose() }

    $band = [System.Drawing.Rectangle]::new(($Phase - 110), $Bounds.Y, 220, ([Math]::Max(1, $Bounds.Height)))
    if (($band.Right -le $Bounds.Left) -or ($band.Left -ge $Bounds.Right)) { return }

    $shineBrush = [System.Drawing.Drawing2D.LinearGradientBrush]::new($band, $Base, $Base, ([System.Drawing.Drawing2D.LinearGradientMode]::Horizontal))
    $blend = [System.Drawing.Drawing2D.ColorBlend]::new(3)
    $blend.Colors    = [System.Drawing.Color[]]@($Base, $Shine, $Base)
    $blend.Positions = [single[]]@(0, 0.5, 1)
    $shineBrush.InterpolationColors = $blend
    $clip = $Graphics.Clip
    try {
        $Graphics.SetClip($Bounds)
        $Graphics.FillRectangle($shineBrush, $band)
    }
    finally {
        $Graphics.Clip = $clip
        $shineBrush.Dispose()
    }
}
