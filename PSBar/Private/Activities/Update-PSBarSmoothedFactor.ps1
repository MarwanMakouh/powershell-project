function Update-PSBarSmoothedFactor {
    <#
    .SYNOPSIS
        Combines a new measurement with the factor learned so far
        (exponential smoothing).

    .DESCRIPTION
        A pure calculation: it changes nothing and always gives the same
        output for the same input.

          new factor = alpha x measurement + (1 - alpha) x old factor

        Alpha (-LearningRate) decides how fast the factor follows new
        measurements: 0.3 means a new activity counts for 30 percent, the
        history for 70. Every older measurement weighs less and less, so a
        party of two years ago still counts, but much less than last month's.
        One unusual activity does not throw the factor off.

        Without an old factor (the first measurement for this type and
        category), the measurement is taken as it is.

        The result is rounded to 4 decimals.

    .PARAMETER Measured
        The measured factor, greater than 0.

    .PARAMETER OldFactor
        The factor learned so far, or $null when there is none.

    .PARAMETER LearningRate
        Alpha, greater than 0 and at most 1. Default: 0.3.

    .EXAMPLE
        Update-PSBarSmoothedFactor -Measured 3 -OldFactor 2 -LearningRate 0.3

        Returns 2.3 (0.3 x 3 + 0.7 x 2).

    .EXAMPLE
        Update-PSBarSmoothedFactor -Measured 3 -OldFactor $null

        Returns 3: without an old factor the measurement is taken over.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'A pure calculation that changes nothing: Update is the verb for "bring a value up to date".')]
    [CmdletBinding()]
    [OutputType([double])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateScript({ if ($_ -le 0) { throw 'The measured factor must be greater than 0.' }; $true })]
        [double]$Measured,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [Nullable[double]]$OldFactor,

        [ValidateScript({ if (($_ -le 0) -or ($_ -gt 1)) { throw 'The learning rate must be greater than 0 and at most 1.' }; $true })]
        [double]$LearningRate = 0.3
    )

    if ($null -eq $OldFactor) {
        return [math]::Round($Measured, 4)
    }
    [math]::Round(($LearningRate * $Measured) + ((1 - $LearningRate) * [double]$OldFactor), 4)
}
