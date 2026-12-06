function Complete-PSBarSync {
    <#
    .SYNOPSIS
        Marks stock counts and deliveries on this endpoint as synchronized.

    .DESCRIPTION
        Runs on an endpoint (bar location) and needs the Manager role. The
        central host calls it through Invoke-Command, with the Ids of the rows
        it has saved in the central database.

        Sets SyncedUtc to the current UTC time for exactly those rows, all in
        one transaction: either every row is marked, or none.

        Only rows that are still open are changed. An Id that does not exist,
        or a row that is synchronized already, is skipped without an error.
        Calling it twice with the same Ids is therefore safe: the second call
        changes nothing. This matters when a confirmation is sent again after
        a sync that broke off.

        Returns one PSBar.SyncCompletion object with CountsUpdated,
        DeliveriesUpdated and SyncedUtc.

    .PARAMETER CountId
        Ids (GUIDs) of the stock counts to mark. May be empty or $null.

    .PARAMETER DeliveryId
        Ids (GUIDs) of the deliveries to mark. May be empty or $null.

    .EXAMPLE
        Complete-PSBarSync -CountId $result.AcceptedCountIds -DeliveryId $result.AcceptedDeliveryIds

        Marks the rows the central host accepted as synchronized.

    .EXAMPLE
        Complete-PSBarSync -DeliveryId '6f1c0a52-3d4b-4c8e-9a51-0b2d7e4f9c13' -WhatIf

        Shows what would be marked, without changing anything.

    .NOTES
        Role:     Manager.
        Runs on:  A bar location.
        Changes:  Sets SyncedUtc of the given rows in the local database.

        Sync-PSBarData calls it. Do not mark rows by hand that are not in
        the central database: they would never be synchronized.

    .LINK
        about_PSBar
    #>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Low')]
    [OutputType('PSBar.SyncCompletion')]
    param (
        [AllowNull()]
        [AllowEmptyCollection()]
        [guid[]]$CountId = @(),

        [AllowNull()]
        [AllowEmptyCollection()]
        [guid[]]$DeliveryId = @()
    )

    Assert-PSBarHostRole -HostRole Endpoint -Reason 'SyncedUtc is set on the endpoint, after the central host saved the rows.'
    Assert-PSBarPermission -Role Manager

    # GUIDs are stored as lowercase text ([guid]::ToString()). Every Id once.
    $countIds    = @($CountId | Where-Object { $null -ne $_ } | ForEach-Object { $_.ToString() } | Select-Object -Unique)
    $deliveryIds = @($DeliveryId | Where-Object { $null -ne $_ } | ForEach-Object { $_.ToString() } | Select-Object -Unique)
    $syncedUtc   = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture)

    $result = [PSCustomObject]@{
        PSTypeName        = 'PSBar.SyncCompletion'
        CountsUpdated     = 0
        DeliveriesUpdated = 0
        SyncedUtc         = $syncedUtc
    }

    if (($countIds.Count + $deliveryIds.Count) -eq 0) {
        Write-Verbose 'No Ids given: nothing to mark.'
        return $result
    }

    $target = "$($countIds.Count) stock count(s) and $($deliveryIds.Count) delivery(ies)"
    if (-not $PSCmdlet.ShouldProcess($target, "Mark as synchronized at $syncedUtc")) {
        return
    }

    try {
        # One UPDATE per Id: the number of Ids stays unlimited and every
        # value is a parameter. "SyncedUtc IS NULL" skips rows that are done.
        $updated = Invoke-PSBarTransaction -ScriptBlock {
            param ($connection)
            $counts = 0
            foreach ($id in $countIds) {
                $counts += [int](Invoke-PSBarQuery -SQLiteConnection $connection -As NonQuery `
                        -Query 'UPDATE StockCount SET SyncedUtc = @SyncedUtc WHERE Id = @Id AND SyncedUtc IS NULL;' `
                        -SqlParameters @{ Id = $id; SyncedUtc = $syncedUtc })
            }
            $deliveries = 0
            foreach ($id in $deliveryIds) {
                $deliveries += [int](Invoke-PSBarQuery -SQLiteConnection $connection -As NonQuery `
                        -Query 'UPDATE Delivery SET SyncedUtc = @SyncedUtc WHERE Id = @Id AND SyncedUtc IS NULL;' `
                        -SqlParameters @{ Id = $id; SyncedUtc = $syncedUtc })
            }
            @{ Counts = $counts; Deliveries = $deliveries }
        }
    }
    catch {
        throw "Could not mark the rows as synchronized; nothing was changed. $($_.Exception.Message)"
    }

    $result.CountsUpdated     = [int]$updated.Counts
    $result.DeliveriesUpdated = [int]$updated.Deliveries

    $skipped = ($countIds.Count + $deliveryIds.Count) - ($result.CountsUpdated + $result.DeliveriesUpdated)
    Write-PSBarLog -Message ("Complete-PSBarSync: marked $($result.CountsUpdated) count(s) and $($result.DeliveriesUpdated) delivery(ies) " +
                             "as synchronized at $syncedUtc; $skipped Id(s) skipped (unknown or done already).") -Level Info
    $result
}
