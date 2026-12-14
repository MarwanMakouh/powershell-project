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
          - the wrapper text "Exception calling ... with N argument(s): "
            is also removed when it stands in the middle of a message, for
            example after "Database query failed: ..."
          - the message lines only: lines of a stack trace ("at ..."), the
            position lines of PowerShell ("+ ...", "At line:...") and
            separators are left out, and a line that repeats is kept once
          - a known cause gets a hint in plain language: "attempt to write a
            readonly database" means the account may not change the
            database folder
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

    # The wrapper text of a .NET method call, also in the middle of a message
    # ('Database query failed: ...  Exception calling "Fill" with "1" argument(s): "..."'):
    # remove it, with the quote that closes the quoted message.
    $wrapper = 'Exception calling "[^"]*" with "\d+" argument\(s\): "'
    $wrappers = [regex]::Matches($text, $wrapper).Count
    if ($wrappers -gt 0) {
        $text = [regex]::Replace($text, $wrapper, '')
        for ($i = 0; ($i -lt $wrappers) -and $text.TrimEnd().EndsWith('"'); $i++) {
            $text = $text.TrimEnd()
            $text = $text.Substring(0, $text.Length - 1)
        }
    }

    $candidates = @($text -split '\r?\n' | ForEach-Object { $_.Trim() } | Where-Object {
            ($_ -ne '') -and ($_ -notmatch '^(at |At line:|At [A-Za-z]:\\|\+ |~+$|-{3,}|CategoryInfo|FullyQualifiedErrorId)')
        })
    # A line that an earlier line already says (the same text, or part of it) is left out.
    $lines = @()
    foreach ($candidate in $candidates) {
        $repeated = $false
        foreach ($kept in $lines) {
            if ($kept.IndexOf($candidate, [StringComparison]::OrdinalIgnoreCase) -ge 0) { $repeated = $true; break }
        }
        if (-not $repeated) { $lines += $candidate }
    }
    if ($text -match 'attempt to write a readonly database') {
        $lines += 'Je account mag de database van PSBar niet wijzigen. Vraag een beheerder om Install-PSBar opnieuw uit te voeren: dat geeft de PSBar-groepen schrijfrechten.'
    }
    $message = ($lines -join [Environment]::NewLine).Trim()
    if ($message -eq '') { $message = 'Unknown error.' }
    if ($message.Length -gt 500) { $message = $message.Substring(0, 497) + '...' }
    $message
}
