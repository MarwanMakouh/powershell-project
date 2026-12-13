function Grant-PSBarBatchLogonRight {
    <#
    .SYNOPSIS
        Gives an account the right "Log on as a batch job" on this computer.

    .DESCRIPTION
        A scheduled task that runs as an account with a stored password logs
        that account on as a batch job. Without the user right
        SeBatchLogonRight ("Log on as a batch job") the task does not start:
        Task Scheduler logs event 104/101 with error 0x80070569
        (ERROR_LOGON_TYPE_NOT_GRANTED). By default Windows Server gives that
        right only to Administrators, Backup Operators and Performance Log
        Users, and Register-ScheduledTask does not add the account.

        This adds only that one right, to only this account, through the local
        security policy (secedit): the account does not become a member of any
        group and gets no other right.

          1. secedit /export of the user rights
          2. when the SID of the account is in SeBatchLogonRight already:
             nothing to do ('Unchanged')
          3. otherwise a policy file with only the line SeBatchLogonRight =
             <current accounts>,*<SID>, applied with secedit /configure
             /areas USER_RIGHTS. Only the rights in the file are set, so the
             other user rights stay as they are

        A group policy that sets "Log on as a batch job" for this computer
        overrides the local policy at its next refresh; then add the account
        in that policy instead.

        The same for a group managed service account ('BAR\gmsa-psbar$'): a
        task that runs as a gMSA also logs it on as a batch job, so it needs
        this right too.

        Needs administrator rights. Supports -WhatIf. Returns one object with
        Target ('SeBatchLogonRight'), Account, Change ('Added' or
        'Unchanged') and Detail (the SID).

    .PARAMETER Account
        The account, as DOMAIN\name, for example 'BAR\svc-psbar'.

    .EXAMPLE
        Grant-PSBarBatchLogonRight -Account 'BAR\svc-psbar'

        Lets the scheduled task DailyRun log on as BAR\svc-psbar.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([PSCustomObject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Account
    )

    try {
        $sid = Get-PSBarAccountSid -Account $Account -ErrorAction Stop
    }
    catch {
        throw "The account '$Account' was not found, so it did not get the right to log on as a batch job: $($_.Exception.Message)"
    }
    $result = [PSCustomObject]@{ Target = 'SeBatchLogonRight'; Account = $Account; Change = 'Unchanged'; Detail = $sid }

    # A temporary work folder changes nothing on the system: also under -WhatIf
    # (which would otherwise reach New-Item and Remove-Item through $WhatIfPreference).
    $work = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath ('psbar-secedit-' + [guid]::NewGuid().ToString('N'))
    $null = New-Item -Path $work -ItemType Directory -Force -Confirm:$false -WhatIf:$false -ErrorAction Stop
    try {
        # --- 1. The current user rights ---
        $exported = Join-Path -Path $work -ChildPath 'export.inf'
        $code = Invoke-PSBarSecedit -ArgumentList '/export', '/cfg', $exported, '/areas', 'USER_RIGHTS', '/quiet'
        if (($code -ne 0) -or -not (Test-Path -LiteralPath $exported -PathType Leaf)) {
            throw "secedit /export failed (exit code $code)."
        }
        $line = Get-Content -LiteralPath $exported -Encoding Unicode | Where-Object { $_ -match '^\s*SeBatchLogonRight\s*=' } | Select-Object -First 1
        $current = @()
        if ($line) {
            $current = @(($line -split '=', 2)[1].Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        }

        # --- 2. Already there? (as *SID; secedit can also list a name) ---
        if (($current -contains "*$sid") -or ($current -contains $Account)) {
            Write-Verbose "$Account may already log on as a batch job."
            return $result
        }

        # --- 3. Add the account, keep the others ---
        if (-not $PSCmdlet.ShouldProcess($env:COMPUTERNAME, "Give $Account the right 'Log on as a batch job' (SeBatchLogonRight)")) { return }
        $policy = Join-Path -Path $work -ChildPath 'batchlogon.inf'
        $database = Join-Path -Path $work -ChildPath 'batchlogon.sdb'
        $content = @(
            '[Unicode]'
            'Unicode=yes'
            '[Version]'
            'signature="$CHICAGO$"'
            'Revision=1'
            '[Privilege Rights]'
            ('SeBatchLogonRight = ' + ((@($current) + "*$sid") -join ','))
        )
        Set-Content -LiteralPath $policy -Value $content -Encoding Unicode -Confirm:$false -ErrorAction Stop
        $code = Invoke-PSBarSecedit -ArgumentList '/configure', '/db', $database, '/cfg', $policy, '/areas', 'USER_RIGHTS', '/quiet'
        if ($code -ne 0) {
            throw "secedit /configure failed (exit code $code); see $env:SystemRoot\security\logs\scesrv.log."
        }
    }
    catch {
        throw "Giving $Account the right to log on as a batch job failed: $($_.Exception.Message)"
    }
    finally {
        Remove-Item -LiteralPath $work -Recurse -Force -Confirm:$false -WhatIf:$false -ErrorAction SilentlyContinue
    }

    $result.Change = 'Added'
    Write-PSBarLog -Message "Gave $Account the right 'Log on as a batch job' on $env:COMPUTERNAME." -Level Info
    $result
}
