function Update-PSBarActivityFactor {
    <#
    .SYNOPSIS
        Learns from the activities that are over how much they change the
        consumption, per activity type and product category.

    .DESCRIPTION
        For every activity that is over and that was not used yet:

          1. The intervals between two counts come from
             Get-PSBarConsumption -Detailed, for the location of the activity
             (or every location for an activity for all locations), from
             -Days days before the activity to -Days days after it. Per
             product category the consumption of the products is added up
             per interval, into a consumption per day. Anomalies (a negative
             consumption) are left out.
          2. An interval counts as an ACTIVITY interval when the activity
             overlaps at least half of it, and as a NORMAL interval when no
             activity at all overlaps it. An interval that is partly covered
             counts for neither.
          3. Measure-PSBarActivityFactor measures the factor per location and
             category: the average per day in the activity intervals divided
             by the average in the normal intervals. At least 3 normal
             intervals and 1 activity interval are needed. The factors of the
             locations are averaged.
          4. Update-PSBarSmoothedFactor combines the measurement with the
             factor learned so far for that type and category (exponential
             smoothing with ActivityLearningRate, default 0.3), and the
             result is written to ActivityFactor, with one more in
             SampleCount.

        An activity is marked as used (FactorProcessedUtc) when at least one
        category got a measurement. Without any measurement it is tried again
        on the next run, because the count after the activity may not have
        been synchronized yet; after -Days days without a measurement it is
        marked as used anyway, because its intervals no longer fall within
        the window.

        Returns one PSBar.ActivityFactorUpdate object per activity and
        category with Activity, Type, Category, Status (Updated), Measured,
        OldFactor, NewFactor, SampleCount, ActivityIntervals and
        NormalIntervals, and one per activity without measurement with
        Status NoMeasurement (tried again later) or Expired (given up).
        Supports -WhatIf.

    .PARAMETER Days
        The window around every activity for the normal intervals, in days
        (7 to 365). Default: 28.

    .EXAMPLE
        Update-PSBarActivityFactor

        Learns from every activity that is over and was not used yet.

    .EXAMPLE
        Update-PSBarActivityFactor -WhatIf | Format-Table Activity, Category, Measured, OldFactor, NewFactor

        Shows what would be learned, without writing the factors.

    .NOTES
        Role:     Manager.
        Runs on:  The central host.
        Changes:  ActivityFactor rows and FactorProcessedUtc of the activities.

        Limitation: an activity can only be measured when there was counted
        right before and right after it, so that an interval covers mainly
        the activity. That matches counting before and after the shift, as
        the bar staff does. An activity in the middle of a long interval
        between two counts gives no measurement.

        The nightly run (Invoke-PSBarScheduledRun) calls this command.

    .LINK
        about_PSBar
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType('PSBar.ActivityFactorUpdate')]
    param (
        [ValidateRange(7, 365)]
        [int]$Days = 28
    )

    Assert-PSBarHostRole -HostRole Central -Reason 'The activity factors are learned centrally.'
    Assert-PSBarPermission -Role Manager

    $config    = Get-PSBarConfig -ErrorAction Stop
    $rate      = [double](Get-PSBarConfigDefault).ActivityLearningRate
    if ($null -ne $config.ActivityLearningRate) { $rate = [double]$config.ActivityLearningRate }
    $culture   = [Globalization.CultureInfo]::InvariantCulture
    $utcStyles = [Globalization.DateTimeStyles]'AdjustToUniversal, AssumeUniversal'
    $isoFormat = 'yyyy-MM-ddTHH:mm:ssZ'
    $now       = [DateTime]::UtcNow
    $nowText   = $now.ToString($isoFormat, $culture)
    $toUtc     = { param ($text) [DateTime]::Parse([string]$text, $culture, $utcStyles) }

    # --- The activities that are over and not used yet -----------------------------------
    $pending = @(Invoke-PSBarQuery -ErrorAction Stop -SqlParameters @{ Now = $nowText } -Query @'
SELECT a.Id, a.Name, a.ActivityTypeId, t.Name AS TypeName, a.LocationId, a.StartUtc, a.EndUtc
  FROM Activity a
  JOIN ActivityType t ON t.Id = a.ActivityTypeId
 WHERE a.EndUtc <= @Now AND a.FactorProcessedUtc IS NULL
 ORDER BY a.EndUtc, a.Id;
'@)
    if ($pending.Count -eq 0) {
        Write-Verbose 'No activity to learn from.'
        return
    }

    # Every activity, of any type: an interval they overlap is not normal.
    $allActivities = @(Invoke-PSBarQuery -ErrorAction Stop -Query 'SELECT LocationId, StartUtc, EndUtc FROM Activity;' | ForEach-Object {
            [PSCustomObject]@{ LocationId = $_.LocationId; Start = (& $toUtc $_.StartUtc); End = (& $toUtc $_.EndUtc) }
        })
    $categoryOf = @{}
    foreach ($row in @(Invoke-PSBarQuery -ErrorAction Stop -Query 'SELECT Id, Category FROM Product;')) {
        $categoryOf[[string]$row.Id] = [string]$row.Category
    }
    $learned = @{}
    foreach ($row in @(Invoke-PSBarQuery -ErrorAction Stop -Query 'SELECT ActivityTypeId, Category, Factor, SampleCount FROM ActivityFactor;')) {
        $learned["$($row.ActivityTypeId)|$($row.Category)"] = @{ Factor = [double]$row.Factor; SampleCount = [int]$row.SampleCount }
    }

    # --- The intervals per location and category, as consumption per day ----------------
    # Sort-Object, not Measure-Object -Minimum: that only takes numbers in Windows PowerShell 5.1.
    $oldestStart = @($pending | ForEach-Object { & $toUtc $_.StartUtc } | Sort-Object)[0]
    $historyDays = [int][math]::Min(3650, [math]::Ceiling(($now - $oldestStart).TotalDays) + $Days + 1)
    $intervals = @(Get-PSBarConsumption -Detailed -Days $historyDays -WarningAction SilentlyContinue -ErrorAction Continue)

    $grouped = @{}   # LocationId|Category|From|To -> consumed and days
    foreach ($interval in $intervals) {
        if ($interval.IsAnomaly) { continue }
        $category = $categoryOf[[string]$interval.ProductId]
        if ([string]::IsNullOrEmpty($category)) { continue }
        $key = "$($interval.LocationId)|$category|$($interval.FromUtc)|$($interval.ToUtc)"
        if (-not $grouped.ContainsKey($key)) {
            $grouped[$key] = [PSCustomObject]@{
                LocationId = [string]$interval.LocationId
                Category   = $category
                From       = (& $toUtc $interval.FromUtc)
                To         = (& $toUtc $interval.ToUtc)
                Consumed   = 0
            }
        }
        $grouped[$key].Consumed += [int]$interval.Consumed
    }
    # Not $days: ForEach-Object runs in this scope, and variable names do not
    # depend on case, so $days would overwrite the parameter $Days.
    $categoryIntervals = @($grouped.Values | ForEach-Object {
            $intervalDays = ($_.To - $_.From).TotalDays
            $_ | Add-Member -NotePropertyName PerDay -NotePropertyValue ($_.Consumed / $intervalDays) -PassThru
        })

    # The part of [From, To] that [Start, End] covers, in hours.
    $overlapHours = {
        param ($From, $To, $Start, $End)
        $begin  = if ($Start -gt $From) { $Start } else { $From }
        $finish = if ($End -lt $To) { $End } else { $To }
        [math]::Max(0, ($finish - $begin).TotalHours)
    }

    # --- Per activity ----------------------------------------------------------------------
    foreach ($activity in $pending) {
        $start = & $toUtc $activity.StartUtc
        $end   = & $toUtc $activity.EndUtc
        $activityLocation = $null
        if (($null -ne $activity.LocationId) -and -not ($activity.LocationId -is [DBNull])) { $activityLocation = [string]$activity.LocationId }
        $windowFrom = $start.AddDays(-$Days)
        $windowTo   = $end.AddDays($Days)

        $candidates = @($categoryIntervals | Where-Object {
                ($_.To -gt $windowFrom) -and ($_.From -lt $windowTo) -and
                (($null -eq $activityLocation) -or ($_.LocationId -eq $activityLocation))
            })

        $measurements = @{}   # category -> list of measured factors (one per location)
        $counts       = @{}   # category -> interval counts
        foreach ($group in @($candidates | Group-Object -Property LocationId, Category)) {
            $locationId = $group.Group[0].LocationId
            $category   = $group.Group[0].Category
            # The activities that apply at this location: its own and those for all locations.
            $here = @($allActivities | Where-Object {
                    ($null -eq $_.LocationId) -or ($_.LocationId -is [DBNull]) -or ([string]$_.LocationId -eq $locationId)
                })
            $activityPerDay = New-Object -TypeName 'System.Collections.Generic.List[double]'
            $normalPerDay   = New-Object -TypeName 'System.Collections.Generic.List[double]'
            foreach ($item in $group.Group) {
                $length = ($item.To - $item.From).TotalHours
                if ((& $overlapHours $item.From $item.To $start $end) -ge ($length / 2)) {
                    $activityPerDay.Add($item.PerDay)
                    continue
                }
                $touched = @($here | Where-Object { (& $overlapHours $item.From $item.To $_.Start $_.End) -gt 0 })
                if ($touched.Count -eq 0) { $normalPerDay.Add($item.PerDay) }
            }
            $measured = Measure-PSBarActivityFactor -ActivityPerDay $activityPerDay.ToArray() -NormalPerDay $normalPerDay.ToArray()
            if ($null -eq $measured) { continue }
            if (-not $measurements.ContainsKey($category)) {
                $measurements[$category] = New-Object -TypeName 'System.Collections.Generic.List[double]'
                $counts[$category] = @{ Activity = 0; Normal = 0 }
            }
            $measurements[$category].Add($measured.Factor)
            $counts[$category].Activity += $measured.ActivityIntervals
            $counts[$category].Normal   += $measured.NormalIntervals
        }

        $label = "$($activity.Name) ($($activity.StartUtc))"
        if ($measurements.Count -eq 0) {
            $expired = ($end.AddDays($Days) -lt $now)
            $status = 'NoMeasurement'
            if ($expired) { $status = 'Expired' }
            if ($expired -and $PSCmdlet.ShouldProcess($label, 'Mark as used without a measurement (too old)')) {
                $null = Invoke-PSBarQuery -As NonQuery -ErrorAction Stop -SqlParameters @{ Id = [string]$activity.Id; Now = $nowText } `
                    -Query 'UPDATE Activity SET FactorProcessedUtc = @Now WHERE Id = @Id;'
            }
            Write-Verbose "No measurement for activity $label`: $status."
            [PSCustomObject]@{
                PSTypeName = 'PSBar.ActivityFactorUpdate'; Activity = [string]$activity.Name; Type = [string]$activity.TypeName
                Category = $null; Status = $status; Measured = $null; OldFactor = $null; NewFactor = $null; SampleCount = $null
                ActivityIntervals = 0; NormalIntervals = 0
            }
            continue
        }

        # Smooth every measured category and write it, with the mark, in one transaction.
        $typeId  = [string]$activity.ActivityTypeId
        $updates = foreach ($category in @($measurements.Keys | Sort-Object)) {
            $measuredFactor = [math]::Round((($measurements[$category] | Measure-Object -Average).Average), 4)
            $key = "$typeId|$category"
            $old = $null
            $samples = 0
            if ($learned.ContainsKey($key)) { $old = $learned[$key].Factor; $samples = $learned[$key].SampleCount }
            $new = Update-PSBarSmoothedFactor -Measured $measuredFactor -OldFactor $old -LearningRate $rate
            [PSCustomObject]@{
                PSTypeName        = 'PSBar.ActivityFactorUpdate'
                Activity          = [string]$activity.Name
                Type              = [string]$activity.TypeName
                Category          = $category
                Status            = 'Updated'
                Measured          = $measuredFactor
                OldFactor         = $old
                NewFactor         = $new
                SampleCount       = $samples + 1
                ActivityIntervals = $counts[$category].Activity
                NormalIntervals   = $counts[$category].Normal
            }
        }
        $updates = @($updates)

        if (-not $PSCmdlet.ShouldProcess($label, "Update the factors of $($updates.Count) categor(y/ies)")) {
            $updates
            continue
        }
        $null = Invoke-PSBarTransaction -ScriptBlock {
            param ($connection)
            foreach ($update in $updates) {
                $parameters = @{ TypeId = $typeId; Category = $update.Category; Factor = $update.NewFactor; SampleCount = $update.SampleCount; Now = $nowText }
                # UPDATE first, INSERT when there was no row: no ON CONFLICT, which
                # SQLite 3.8.8.3 (Windows PowerShell 5.1) does not know.
                $changed = [int](Invoke-PSBarQuery -SQLiteConnection $connection -As NonQuery -SqlParameters $parameters `
                        -Query 'UPDATE ActivityFactor SET Factor = @Factor, SampleCount = @SampleCount, UpdatedUtc = @Now WHERE ActivityTypeId = @TypeId AND Category = @Category;')
                if ($changed -eq 0) {
                    $null = Invoke-PSBarQuery -SQLiteConnection $connection -As NonQuery -SqlParameters $parameters `
                        -Query 'INSERT INTO ActivityFactor (ActivityTypeId, Category, Factor, SampleCount, UpdatedUtc) VALUES (@TypeId, @Category, @Factor, @SampleCount, @Now);'
                }
            }
            $null = Invoke-PSBarQuery -SQLiteConnection $connection -As NonQuery -SqlParameters @{ Id = [string]$activity.Id; Now = $nowText } `
                -Query 'UPDATE Activity SET FactorProcessedUtc = @Now WHERE Id = @Id;'
        }
        # The next activity of the same type builds on these factors.
        foreach ($update in $updates) {
            $learned["$typeId|$($update.Category)"] = @{ Factor = $update.NewFactor; SampleCount = $update.SampleCount }
        }
        Write-PSBarLog -Level Info -Message ("Update-PSBarActivityFactor: activity $label, " +
            (($updates | ForEach-Object { "$($_.Category) $($_.OldFactor) -> $($_.NewFactor)" }) -join ', ') + '.')
        $updates
    }
}
