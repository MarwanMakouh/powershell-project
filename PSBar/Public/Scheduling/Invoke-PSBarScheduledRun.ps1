function Invoke-PSBarScheduledRun {
    <#
    .SYNOPSIS
        The nightly run of the central host: sync, stock check, order proposal and daily report.

    .DESCRIPTION
        Runs on the central host and needs the Manager role. This is what the
        scheduled task DailyRun starts every night, as the service account.
        The steps:

          a. Sync           Sync-PSBarData for every bar location
          Factors           Update-PSBarActivityFactor: learn from the
                            activities that are over (version 1.1.0). A
                            problem here gives a Warning, never Failed: the
                            run works without the factors.
          Drift             Get-PSBarDrift: every bar location compared with
                            its desired state (version 1.2.0). Drift gives a
                            Warning; nothing is corrected, that is
                            Repair-PSBarEndpoint. A resource the service
                            account cannot read (the Maintenance task of
                            SYSTEM) is listed as not checked, not as drift.
          b. BelowMinimum   Get-PSBarStock -BelowMinimum for every location
          c. Proposal       only on a day in ProposalDays (local date):
                            Get-PSBarOrderProposal, exported to Excel in
                            ExportPath (CSV when ImportExcel is missing)
          d. Report         one daily report to Mail.To: the sync result per
                            bar location, the unreachable bar locations, the
                            rejected rows, the drift, the products below the minimum per
                            location, and on a proposal day the proposal as
                            attachment
          e. RunLog         the result as JSON in
                            $env:ProgramData\PSBar\runs\last-run.json, plus a
                            copy run-<yyyyMMdd-HHmmss>.json; only the newest
                            30 copies are kept

        Every step runs in its own try/catch: a step that fails is recorded
        and the next step still runs. The report says which steps failed, and
        the JSON file is written also after an error.

        Step status: Success, Warning (it ran, but something needs attention,
        for example an unreachable bar location), Failed or Skipped.
        Overall status: Failed when any step failed, CompletedWithWarnings
        when any step has a warning, otherwise Success.

        $LASTEXITCODE becomes 0 (Success), 1 (CompletedWithWarnings) or 2
        (Failed), so the script of the scheduled task can pass it on and
        Task Scheduler shows the right "Last Run Result".

        Returns one PSBar.ScheduledRunResult object with StartedUtc,
        DurationSeconds, Status, ExitCode and Steps (per step: Name, Status,
        Message, DurationSeconds and Details).

    .EXAMPLE
        Invoke-PSBarScheduledRun

        Runs the nightly steps now, for example to test them.

    .EXAMPLE
        (Invoke-PSBarScheduledRun).Steps | Format-Table Name, Status, Message -Wrap

        Shows the result of every step.

    .NOTES
        Role:     Manager.
        Runs on:  The central host.
        Changes:  Synchronizes, writes the export and the run files in
                  runs, and sends the daily report.

        The service account of the DailyRun task needs the Manager role
        (in the lab svc-psbar is a member of PSBar-Managers) and Modify
        rights on the data, log, export and runs folders, which
        Initialize-PSBarCentral -ServiceAccount gives.

    .LINK
        about_PSBar
    #>
    [CmdletBinding()]
    [OutputType('PSBar.ScheduledRunResult')]
    param ()

    Assert-PSBarHostRole -HostRole Central -Reason 'The nightly run synchronizes and reports from the central host.'
    Assert-PSBarPermission -Role Manager

    $isoFormat = 'yyyy-MM-ddTHH:mm:ssZ'
    $culture   = [Globalization.CultureInfo]::InvariantCulture
    $started   = [DateTime]::UtcNow
    $clock     = [Diagnostics.Stopwatch]::StartNew()
    $steps     = New-Object -TypeName 'System.Collections.Generic.List[object]'
    $config    = Get-PSBarConfig -ErrorAction Stop
    # What one step hands to a later one. A hashtable is a reference, so a
    # step can fill it from inside its own script block.
    $shared    = @{ SyncResults = @(); Drift = @(); BelowMinimum = @(); ProposalFiles = @() }
    Write-PSBarLog -Message 'Invoke-PSBarScheduledRun: started.' -Level Info

    # Runs one step: its own try/catch, so a failure never stops the next step.
    # The script block returns @{ Status; Message; Details }.
    $runStep = {
        param ($Name, [scriptblock]$Action)
        $stepClock = [Diagnostics.Stopwatch]::StartNew()
        try {
            $outcome = & $Action
        }
        catch {
            $outcome = @{ Status = 'Failed'; Message = $_.Exception.Message; Details = $null }
        }
        $step = [PSCustomObject]@{
            Name            = $Name
            Status          = $outcome.Status
            Message         = $outcome.Message
            DurationSeconds = [math]::Round($stepClock.Elapsed.TotalSeconds, 1)
            Details         = $outcome.Details
        }
        $steps.Add($step)
        $level = 'Info'
        if ($step.Status -eq 'Failed') { $level = 'Error' }
        elseif ($step.Status -eq 'Warning') { $level = 'Warning' }
        Write-PSBarLog -Message "Invoke-PSBarScheduledRun ${Name}: $($step.Status). $($step.Message)" -Level $level
        $step
    }

    # --- a. Sync ---------------------------------------------------------------------------
    $syncStep = & $runStep 'Sync' {
        $results = @(Sync-PSBarData -Confirm:$false -ErrorAction Stop)
        $shared.SyncResults = $results
        $problems = @($results | Where-Object { @('Synced', 'NothingToSync') -notcontains $_.Status })
        $summary = ($results | ForEach-Object { "$($_.HostName) $($_.Status)" }) -join ', '
        $status = 'Success'
        if ($problems.Count -gt 0) { $status = 'Warning' }
        @{
            Status  = $status
            Message = "$($results.Count) bar location(s): $summary."
            Details = @($results | Select-Object -Property HostName, Status, CountsPulled, DeliveriesPulled, RowsRejected, ClockSkewSeconds, Message)
        }
    }

    # --- Factors: learn from the activities that are over ------------------------------------
    # After the sync, so the counts after an activity are in, and before the
    # proposal, so it uses the newest factors.
    $null = & $runStep 'Factors' {
        try {
            $updates = @(Update-PSBarActivityFactor -Confirm:$false -ErrorAction Stop)
        }
        catch {
            return @{ Status = 'Warning'; Message = "Could not learn the activity factors: $($_.Exception.Message)"; Details = $null }
        }
        $updated = @($updates | Where-Object { $_.Status -eq 'Updated' })
        $activities = @($updates | ForEach-Object { $_.Activity } | Sort-Object -Unique)
        @{
            Status  = 'Success'
            Message = "$($activities.Count) activity(ies), $($updated.Count) factor(s) updated."
            Details = @($updates | Select-Object -Property Activity, Type, Category, Status, OldFactor, NewFactor)
        }
    }

    # --- Drift: the bar locations compared with their desired state ---------------------------------
    $null = & $runStep 'Drift' {
        $hosts = @(Get-PSBarEndpointList -Config $config -ErrorAction Stop | ForEach-Object { $_.HostName })
        if ($hosts.Count -eq 0) {
            return @{ Status = 'Success'; Message = 'No bar locations in the configuration.'; Details = $null }
        }
        $throttle = [int]$config.ThrottleLimit
        if ($throttle -lt 1) { $throttle = 5 }
        $driftErrors = $null
        $found = @(Get-PSBarDrift -HostName $hosts -ThrottleLimit $throttle -ErrorAction SilentlyContinue -ErrorVariable driftErrors)
        $shared.Drift = $found
        $drifted   = @($found | Where-Object { $_.InDesiredState -eq $false })
        $unchecked = @($found | Where-Object { ($_.Reachable -eq $true) -and ($null -eq $_.InDesiredState) })
        $status = 'Success'
        if (($drifted.Count -gt 0) -or (@($driftErrors).Count -gt 0)) { $status = 'Warning' }
        $message = "$($drifted.Count) drift(s) at $(@($drifted | ForEach-Object { $_.HostName } | Sort-Object -Unique).Count) bar location(s), $($unchecked.Count) resource(s) not checked."
        if (@($driftErrors).Count -gt 0) { $message += ' ' + ((@($driftErrors) | ForEach-Object { $_.Exception.Message }) -join ' ') }
        @{
            Status  = $status
            Message = $message
            Details = @($drifted + $unchecked | Select-Object -Property HostName, Resource, Severity, InDesiredState, Expected, Actual, Message)
        }
    }

    # --- b. Products below the minimum -------------------------------------------------------
    $null = & $runStep 'BelowMinimum' {
        $rows = @(Get-PSBarStock -BelowMinimum -WarningAction SilentlyContinue -ErrorAction Stop)
        $shared.BelowMinimum = $rows
        $locations = @($rows | ForEach-Object { $_.Location } | Sort-Object -Unique)
        @{
            Status  = 'Success'
            Message = "$($rows.Count) product(s) below the minimum at $($locations.Count) location(s)."
            Details = @($rows | Select-Object -Property Location, Product, CurrentStock, MinStock)
        }
    }

    # --- c. Order proposal, only on a proposal day ---------------------------------------------
    $today        = (Get-Date).DayOfWeek.ToString()
    $proposalDays = @($config.ProposalDays)
    $null = & $runStep 'Proposal' {
        if ($proposalDays -notcontains $today) {
            return @{ Status = 'Skipped'; Message = "$today is not a proposal day ($($proposalDays -join ', '))."; Details = $null }
        }
        $lines = @(Get-PSBarOrderProposal -WarningAction SilentlyContinue -ErrorAction Stop)
        if ($lines.Count -eq 0) {
            return @{ Status = 'Success'; Message = 'Nothing to order.'; Details = $null }
        }
        $status = 'Success'
        $note   = 'Excel'
        try {
            $files = @($lines | Export-PSBarOrderProposal -Format Excel -Force -Confirm:$false -ErrorAction Stop)
        }
        catch {
            if ($_.Exception.Message -notlike '*ImportExcel*') { throw }
            $files  = @($lines | Export-PSBarOrderProposal -Format Csv -Force -Confirm:$false -ErrorAction Stop)
            $status = 'Warning'
            $note   = 'CSV, because ImportExcel is not installed'
        }
        $shared.ProposalFiles = @($files | ForEach-Object { $_.FullName })
        @{
            Status  = $status
            Message = "$($lines.Count) line(s) for $(@($lines | ForEach-Object { $_.Supplier } | Sort-Object -Unique).Count) supplier(s), exported as $note."
            Details = @($files | ForEach-Object { $_.FullName })
        }
    }

    # --- d. Daily report ----------------------------------------------------------------------
    $null = & $runStep 'Report' {
        $to = [string]$config.Mail['To']
        if ([string]::IsNullOrWhiteSpace($to)) {
            throw 'Mail.To is not set in the configuration, so the daily report was not sent.'
        }
        $syncResults   = @($shared.SyncResults)
        $belowMinimum  = @($shared.BelowMinimum)
        $proposalFiles = @($shared.ProposalFiles)
        $encode = { param ($value) [System.Net.WebUtility]::HtmlEncode([string]$value) }
        $date   = (Get-Date).ToString('yyyy-MM-dd', $culture)
        $html   = New-Object -TypeName System.Text.StringBuilder
        $null = $html.AppendLine("<h1>PSBar daily report $date</h1>")

        # Steps that need attention first.
        $attention = @($steps | Where-Object { @('Failed', 'Warning') -contains $_.Status })
        if ($attention.Count -gt 0) {
            $null = $html.AppendLine('<h2>Needs attention</h2><ul>')
            foreach ($step in $attention) {
                $null = $html.AppendLine("<li><b>$(& $encode $step.Name): $(& $encode $step.Status)</b> - $(& $encode $step.Message)</li>")
            }
            $null = $html.AppendLine('</ul>')
        }

        $null = $html.AppendLine('<h2>Synchronization</h2>')
        if ($syncStep.Status -eq 'Failed') {
            $null = $html.AppendLine("<p>The synchronization failed: $(& $encode $syncStep.Message)</p>")
        }
        else {
            $null = $html.AppendLine('<table border="1" cellpadding="4" cellspacing="0" style="border-collapse:collapse"><tr><th>Bar location</th><th>Status</th><th>Counts</th><th>Deliveries</th><th>Rejected</th><th>Message</th></tr>')
            foreach ($result in $syncResults) {
                $null = $html.AppendLine(('<tr><td>{0}</td><td>{1}</td><td>{2}</td><td>{3}</td><td>{4}</td><td>{5}</td></tr>' -f
                        (& $encode $result.HostName), (& $encode $result.Status), (& $encode $result.CountsPulled),
                        (& $encode $result.DeliveriesPulled), (& $encode $result.RowsRejected), (& $encode $result.Message)))
            }
            $null = $html.AppendLine('</table>')

            $unreachable = @($syncResults | Where-Object { $_.Status -eq 'Unreachable' })
            $null = $html.AppendLine('<h2>Unreachable bar locations</h2>')
            if ($unreachable.Count -eq 0) {
                $null = $html.AppendLine('<p>None.</p>')
            }
            else {
                $null = $html.AppendLine('<ul>')
                foreach ($result in $unreachable) { $null = $html.AppendLine("<li>$(& $encode $result.HostName): $(& $encode $result.Message)</li>") }
                $null = $html.AppendLine('</ul>')
            }

            $rejected = @($syncResults | Where-Object { [int]$_.RowsRejected -gt 0 })
            $null = $html.AppendLine('<h2>Rejected rows</h2>')
            if ($rejected.Count -eq 0) {
                $null = $html.AppendLine('<p>None.</p>')
            }
            else {
                $null = $html.AppendLine('<ul>')
                foreach ($result in $rejected) {
                    $null = $html.AppendLine("<li>$(& $encode $result.HostName): $(& $encode $result.RowsRejected) row(s). $(& $encode $result.Message)</li>")
                }
                $null = $html.AppendLine('</ul>')
            }
        }

        $null = $html.AppendLine('<h2>Drift</h2>')
        $drifted   = @($shared.Drift | Where-Object { $_.InDesiredState -eq $false } | Sort-Object -Property HostName, Resource)
        $unchecked = @($shared.Drift | Where-Object { ($_.Reachable -eq $true) -and ($null -eq $_.InDesiredState) } | Sort-Object -Property HostName, Resource)
        if ($drifted.Count -eq 0) {
            $null = $html.AppendLine('<p>Every bar location that was checked is in its desired state.</p>')
        }
        else {
            $null = $html.AppendLine('<p>Repair-PSBarEndpoint corrects this.</p>')
            $null = $html.AppendLine('<table border="1" cellpadding="4" cellspacing="0" style="border-collapse:collapse"><tr><th>Bar location</th><th>Resource</th><th>Severity</th><th>Expected</th><th>Found</th></tr>')
            foreach ($item in $drifted) {
                $null = $html.AppendLine(('<tr><td>{0}</td><td>{1}</td><td>{2}</td><td>{3}</td><td>{4}</td></tr>' -f
                        (& $encode $item.HostName), (& $encode $item.Resource), (& $encode $item.Severity), (& $encode $item.Expected), (& $encode $item.Actual)))
            }
            $null = $html.AppendLine('</table>')
        }
        if ($unchecked.Count -gt 0) {
            $null = $html.AppendLine('<p>Not checked:</p><ul>')
            foreach ($item in $unchecked) { $null = $html.AppendLine("<li>$(& $encode $item.HostName) $(& $encode $item.Resource): $(& $encode $item.Message)</li>") }
            $null = $html.AppendLine('</ul>')
        }

        $null = $html.AppendLine('<h2>Below the minimum</h2>')
        if ($belowMinimum.Count -eq 0) {
            $null = $html.AppendLine('<p>No product is below its minimum.</p>')
        }
        foreach ($group in @($belowMinimum | Group-Object -Property Location | Sort-Object -Property Name)) {
            $null = $html.AppendLine("<h3>$(& $encode $group.Name)</h3><table border=`"1`" cellpadding=`"4`" cellspacing=`"0`" style=`"border-collapse:collapse`"><tr><th>Product</th><th>Stock</th><th>Minimum</th></tr>")
            foreach ($row in @($group.Group | Sort-Object -Property Product)) {
                $null = $html.AppendLine("<tr><td>$(& $encode $row.Product)</td><td>$(& $encode $row.CurrentStock)</td><td>$(& $encode $row.MinStock)</td></tr>")
            }
            $null = $html.AppendLine('</table>')
        }

        $null = $html.AppendLine('<h2>Order proposal</h2>')
        $proposalStep = $steps | Where-Object { $_.Name -eq 'Proposal' } | Select-Object -First 1
        $null = $html.AppendLine("<p>$(& $encode $proposalStep.Message)$(if ($proposalFiles.Count -gt 0) { ' The proposal is attached.' })</p>")

        $statusSoFar = 'Success'
        if (@($steps | Where-Object { $_.Status -eq 'Failed' }).Count -gt 0) { $statusSoFar = 'Failed' }
        elseif (@($steps | Where-Object { $_.Status -eq 'Warning' }).Count -gt 0) { $statusSoFar = 'CompletedWithWarnings' }

        $mailParameters = @{ To = $to; Subject = "PSBar daily report $date - $statusSoFar"; HtmlBody = $html.ToString(); ErrorAction = 'Stop' }
        if ($proposalFiles.Count -gt 0) { $mailParameters['Attachment'] = $proposalFiles }
        $mail = Send-PSBarMail @mailParameters
        @{ Status = 'Success'; Message = "Sent to $to ($($mail.DeliveryMethod))."; Details = $mail.Path }
    }

    # --- e. Result as JSON, also after an error ----------------------------------------------------
    $buildResult = {
        $overall = 'Success'
        if (@($steps | Where-Object { $_.Status -eq 'Failed' }).Count -gt 0) { $overall = 'Failed' }
        elseif (@($steps | Where-Object { $_.Status -eq 'Warning' }).Count -gt 0) { $overall = 'CompletedWithWarnings' }
        $exitCode = 0
        if ($overall -eq 'CompletedWithWarnings') { $exitCode = 1 }
        elseif ($overall -eq 'Failed') { $exitCode = 2 }
        [PSCustomObject]@{
            PSTypeName      = 'PSBar.ScheduledRunResult'
            StartedUtc      = $started.ToString($isoFormat, $culture)
            DurationSeconds = [math]::Round($clock.Elapsed.TotalSeconds, 1)
            Status          = $overall
            ExitCode        = $exitCode
            HostName        = $env:COMPUTERNAME
            Steps           = $steps.ToArray()
        }
    }

    $null = & $runStep 'RunLog' {
        $runsFolder = Join-Path -Path $env:ProgramData -ChildPath 'PSBar\runs'
        if (-not (Test-Path -LiteralPath $runsFolder -PathType Container)) {
            $null = New-Item -Path $runsFolder -ItemType Directory -Force -ErrorAction Stop
        }
        # The result of the steps so far: this step can only record itself
        # after it wrote the file.
        $json = (& $buildResult) | ConvertTo-Json -Depth 6
        $utf8 = New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $false
        $copy = Join-Path -Path $runsFolder -ChildPath ("run-{0}.json" -f $started.ToString('yyyyMMdd-HHmmss', $culture))
        [IO.File]::WriteAllText($copy, $json, $utf8)
        [IO.File]::WriteAllText((Join-Path -Path $runsFolder -ChildPath 'last-run.json'), $json, $utf8)
        # Keep the newest 30 copies; the name sorts by time.
        $old = @(Get-ChildItem -LiteralPath $runsFolder -Filter 'run-*.json' -File | Sort-Object -Property Name -Descending | Select-Object -Skip 30)
        foreach ($file in $old) { Remove-Item -LiteralPath $file.FullName -Force -ErrorAction SilentlyContinue }
        @{ Status = 'Success'; Message = "Written to $copy and last-run.json; $($old.Count) old copy(ies) removed."; Details = $copy }
    }

    $result = & $buildResult
    $status = $result.Status
    $level  = 'Info'
    if ($status -eq 'Failed') { $level = 'Error' }
    elseif ($status -eq 'CompletedWithWarnings') { $level = 'Warning' }
    Write-PSBarLog -Message "Invoke-PSBarScheduledRun: $status in $($result.DurationSeconds) s." -Level $level

    # For the script of the scheduled task: exit $LASTEXITCODE.
    $global:LASTEXITCODE = $result.ExitCode
    $result
}
