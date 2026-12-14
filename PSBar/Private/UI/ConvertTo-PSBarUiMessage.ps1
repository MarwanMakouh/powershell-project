function ConvertTo-PSBarUiMessage {
    <#
    .SYNOPSIS
        Turns an error into a short message for a person, without a stack trace.

    .DESCRIPTION
        A pure function, used by Show-PSBarUiError. From an ErrorRecord, an
        exception or a text it keeps only what a user can act on:

          - the innermost meaningful exception: a .NET method call wraps the
            real error in a MethodInvocationException ("Exception calling
            ... with 1 argument(s): ..."), reflection in a
            TargetInvocationException; those wrappers are skipped
          - the message lines only: lines of a stack trace ("at ..."), the
            position lines of PowerShell ("+ ...", "At line:...") and
            separators are left out
          - at most 500 characters

        Never returns the stack trace or the script position. Those belong
        in the log, not in front of the user.

    .PARAMETER InputObject
        An ErrorRecord, an exception or a text.

    .EXAMPLE
        try { Get-PSBarStock -ErrorAction Stop } catch { ConvertTo-PSBarUiMessage -InputObject $_ }

        Returns only the message of the error.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [object]$InputObject
    )

    $exception = $null
    if ($InputObject -is [System.Management.Automation.ErrorRecord]) {
        $exception = $InputObject.Exception
    }
    elseif ($InputObject -is [System.Exception]) {
        $exception = $InputObject
    }

    $text = [string]$InputObject
    if ($null -ne $exception) {
        while (($null -ne $exception.InnerException) -and
               (($exception -is [System.Management.Automation.MethodInvocationException]) -or
                ($exception -is [System.Reflection.TargetInvocationException]) -or
                ($exception -is [System.AggregateException]))) {
            $exception = $exception.InnerException
        }
        $text = [string]$exception.Message
    }

    # Still the wrapper text (for example when it came in as text)? Keep the quoted message.
    if ($text -match '^Exception calling ".+?" with ".+?" argument\(s\): "(?<message>[\s\S]*)"\s*$') {
        $text = $Matches['message']
    }

    $lines = @($text -split '\r?\n' | ForEach-Object { $_.Trim() } | Where-Object {
            ($_ -ne '') -and ($_ -notmatch '^(at |At line:|At [A-Za-z]:\\|\+ |~+$|-{3,}|CategoryInfo|FullyQualifiedErrorId)')
        })
    $message = ($lines -join [Environment]::NewLine).Trim()
    if ($message -eq '') { $message = 'Unknown error.' }
    if ($message.Length -gt 500) { $message = $message.Substring(0, 497) + '...' }
    $message
}
