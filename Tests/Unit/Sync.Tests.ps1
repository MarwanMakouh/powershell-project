BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Import-Module -Name (Join-Path -Path $repoRoot -ChildPath 'PSBar\PSBar.psd1') -Force

    # The Location row of each host in the central database.
    $locationIds = @{
        'PSBAR-CAFE' = 'aaaaaaaa-0000-0000-0000-000000000001'
        'PSBAR-AFD1' = 'aaaaaaaa-0000-0000-0000-000000000002'
    }
    $productId = 'bbbbbbbb-0000-0000-0000-000000000001'

    # The answer of Export-PSBarPendingData on one host, the way the remote
    # script returns it: the data serialized with depth 5.
    function New-ExportAnswer {
        param (
            [string]$ComputerName,
            [int]$Counts = 1,
            [int]$Deliveries = 0,
            [bool]$HasMore = $false,
            [double]$SkewSeconds = 0
        )
        $locationId = $locationIds[$ComputerName]
        $countRows = @()
        for ($i = 0; $i -lt $Counts; $i++) {
            $countRows += [PSCustomObject]@{
                Id         = [guid]::NewGuid().ToString()
                LocationId = $locationId
                CountedUtc = '2026-12-01T10:00:00Z'
                CountedBy  = 'BAR\teller1'
                Lines      = @([PSCustomObject]@{ ProductId = $productId; Quantity = 10 })
            }
        }
        $deliveryRows = @()
        for ($i = 0; $i -lt $Deliveries; $i++) {
            $deliveryRows += [PSCustomObject]@{
                Id           = [guid]::NewGuid().ToString()
                LocationId   = $locationId
                ProductId    = $productId
                Quantity     = 24
                DeliveredUtc = '2026-12-01T11:00:00Z'
                RegisteredBy = 'BAR\manager1'
            }
        }
        $data = [PSCustomObject]@{
            PSTypeName = 'PSBar.PendingData'
            LocationId = $locationId
            HostName   = $ComputerName
            UtcNow     = [DateTime]::UtcNow.AddSeconds($SkewSeconds).ToString('o')
            Counts     = $countRows
            Deliveries = $deliveryRows
            HasMore    = $HasMore
        }
        [PSCustomObject]@{
            PSComputerName = $ComputerName
            Success        = $true
            Error          = ''
            Data           = [System.Management.Automation.PSSerializer]::Serialize($data, 5)
        }
    }

    # A connection error for one host, as remoting writes it: a
    # non-terminating error (-ErrorAction Continue, also inside a mock).
    function Write-ConnectionError {
        param ([string]$ComputerName)
        Write-Error -Message "[$ComputerName] Connecting to remote server $ComputerName failed: The WinRM client cannot complete the operation." `
                    -TargetObject $ComputerName -ErrorAction Continue
    }
}

Describe 'Sync-PSBarData' {
    BeforeEach {
        Mock -ModuleName PSBar -CommandName Assert-PSBarHostRole -MockWith { }
        Mock -ModuleName PSBar -CommandName Assert-PSBarPermission -MockWith { }
        Mock -ModuleName PSBar -CommandName Write-PSBarLog -MockWith { }
        Mock -ModuleName PSBar -CommandName Get-PSBarConfig -MockWith {
            @{
                HostRole                  = 'Central'
                ThrottleLimit             = 5
                ClockSkewThresholdSeconds = 120
                SyncBatchSize             = 500
                Endpoints                 = @(
                    @{ HostName = 'PSBAR-CAFE'; LocationName = 'Cafetaria' }
                    @{ HostName = 'PSBAR-AFD1'; LocationName = 'Afdelingsbar' }
                )
            }
        }

        # --- The central database: the Location lookup and the SyncLog rows ---
        # Pester 6 does not fall back to the real command: any other query fails.
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -MockWith { throw "Unexpected query: $Query" }
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -like '*FROM Location*' } -MockWith {
            $locationIds[$SqlParameters.HostName]
        }
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -like 'INSERT INTO SyncLog*' } -MockWith { 1 }
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -like '*UPDATE SyncLog*' } -MockWith { 1 }

        # --- Saving centrally: everything is accepted and new ---
        Mock -ModuleName PSBar -CommandName Merge-PSBarPendingData -MockWith {
            $countIds    = [string[]]@($InputObject.Counts | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_.Id })
            $deliveryIds = [string[]]@($InputObject.Deliveries | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_.Id })
            [PSCustomObject]@{
                PSTypeName               = 'PSBar.MergeResult'
                AcceptedCountIds         = $countIds
                AcceptedDeliveryIds      = $deliveryIds
                Rejected                 = @()
                CountsInserted           = $countIds.Count
                CountsAlreadyPresent     = 0
                DeliveriesInserted       = $deliveryIds.Count
                DeliveriesAlreadyPresent = 0
                RowsRejected             = 0
                ArrivedUtc               = '2026-12-03T12:00:00Z'
            }
        }
        Mock -ModuleName PSBar -CommandName Get-PSBarCatalog -MockWith { [PSCustomObject]@{ Products = @() } }

        # --- Remoting: fake sessions. -RemoveParameterType lets the mocks take
        # them, a real PSSession cannot be made without a remote host. ---
        Mock -ModuleName PSBar -CommandName New-PSSession -MockWith {
            foreach ($computer in $ComputerName) { [PSCustomObject]@{ ComputerName = $computer; State = 'Opened' } }
        }
        Mock -ModuleName PSBar -CommandName Remove-PSSession -RemoveParameterType Session -MockWith { }

        # What each host answers to the export, round after round. A host
        # without (more) answers has nothing waiting.
        $exportAnswers = @{}
        Mock -ModuleName PSBar -CommandName Invoke-Command -RemoveParameterType Session -MockWith { throw 'Unexpected Invoke-Command.' }
        Mock -ModuleName PSBar -CommandName Invoke-Command -RemoveParameterType Session `
             -ParameterFilter { $ScriptBlock.ToString() -like '*Import-PSBarCatalog*' } -MockWith {
            foreach ($item in @($Session)) {
                [PSCustomObject]@{ PSComputerName = $item.ComputerName; Success = $true; Error = ''; Summary = 'Product 0 new, 0 updated' }
            }
        }
        Mock -ModuleName PSBar -CommandName Invoke-Command -RemoveParameterType Session `
             -ParameterFilter { $ScriptBlock.ToString() -like '*Export-PSBarPendingData*' } -MockWith {
            foreach ($item in @($Session)) {
                $queue = $exportAnswers[$item.ComputerName]
                if (($null -ne $queue) -and ($queue.Count -gt 0)) {
                    $next = $queue.Dequeue()
                    if ($next -is [scriptblock]) { & $next $item.ComputerName } else { $next }
                }
                else {
                    New-ExportAnswer -ComputerName $item.ComputerName -Counts 0
                }
            }
        }
        Mock -ModuleName PSBar -CommandName Invoke-Command -RemoveParameterType Session `
             -ParameterFilter { $ScriptBlock.ToString() -like '*Complete-PSBarSync*' } -MockWith {
            [PSCustomObject]@{
                Success           = $true
                Error             = ''
                CountsUpdated     = @($ArgumentList[0]).Count
                DeliveriesUpdated = @($ArgumentList[1]).Count
            }
        }

        # Adds the answers of one host to the export queue.
        function Set-ExportAnswer {
            param ([string]$ComputerName, [object[]]$Answer)
            $queue = New-Object -TypeName 'System.Collections.Queue'
            foreach ($item in $Answer) { $queue.Enqueue($item) }
            $exportAnswers[$ComputerName] = $queue
        }
    }

    It 'refuses without the Manager role, before contacting any host' {
        Mock -ModuleName PSBar -CommandName Assert-PSBarPermission -MockWith { throw 'Access denied: this action needs the role Manager.' }

        { Sync-PSBarData } | Should -Throw -ExpectedMessage '*Manager*'
        Should -Invoke -ModuleName PSBar -CommandName New-PSSession -Times 0 -Exactly
        Should -Invoke -ModuleName PSBar -CommandName Invoke-PSBarQuery -Times 0 -Exactly
    }

    It 'writes nothing and contacts no host under -WhatIf' {
        $results = @(Sync-PSBarData -WhatIf)

        $results.Count | Should -Be 0
        Should -Invoke -ModuleName PSBar -CommandName Invoke-PSBarQuery -Times 0 -Exactly
        Should -Invoke -ModuleName PSBar -CommandName New-PSSession -Times 0 -Exactly
        Should -Invoke -ModuleName PSBar -CommandName Invoke-Command -Times 0 -Exactly
        Should -Invoke -ModuleName PSBar -CommandName Merge-PSBarPendingData -Times 0 -Exactly
    }

    It 'synchronizes every endpoint of the configuration and confirms the accepted rows' {
        Set-ExportAnswer -ComputerName 'PSBAR-CAFE' -Answer @(New-ExportAnswer -ComputerName 'PSBAR-CAFE' -Counts 2 -Deliveries 1)

        $results = @(Sync-PSBarData)

        $results.Count | Should -Be 2
        $results[0].PSObject.TypeNames | Should -Contain 'PSBar.SyncResult'
        $results[0].HostName | Should -Be 'PSBAR-CAFE'
        $results[0].Status | Should -Be 'Synced'
        $results[0].CountsPulled | Should -Be 2
        $results[0].DeliveriesPulled | Should -Be 1
        $results[0].RowsRejected | Should -Be 0
        $results[1].HostName | Should -Be 'PSBAR-AFD1'
        $results[1].Status | Should -Be 'NothingToSync'
        # One parallel export for both hosts; a confirmation only where rows were accepted.
        Should -Invoke -ModuleName PSBar -CommandName Invoke-Command -Times 1 -Exactly -ParameterFilter {
            ($ScriptBlock.ToString() -like '*Export-PSBarPendingData*') -and (@($Session).Count -eq 2)
        }
        Should -Invoke -ModuleName PSBar -CommandName Invoke-Command -Times 1 -Exactly -ParameterFilter {
            ($ScriptBlock.ToString() -like '*Complete-PSBarSync*') -and (@($ArgumentList[0]).Count -eq 2) -and (@($ArgumentList[1]).Count -eq 1)
        }
        Should -Invoke -ModuleName PSBar -CommandName Remove-PSSession -Times 2 -Exactly
    }

    It 'marks an unreachable host as Unreachable and synchronizes the others' {
        Mock -ModuleName PSBar -CommandName New-PSSession -MockWith {
            [PSCustomObject]@{ ComputerName = 'PSBAR-CAFE'; State = 'Opened' }
            Write-ConnectionError -ComputerName 'PSBAR-AFD1'
        }
        Set-ExportAnswer -ComputerName 'PSBAR-CAFE' -Answer @(New-ExportAnswer -ComputerName 'PSBAR-CAFE' -Counts 1)

        $results = @(Sync-PSBarData 2>$null)

        $results[0].Status | Should -Be 'Synced'
        $results[1].Status | Should -Be 'Unreachable'
        $results[1].Message | Should -BeLike 'Could not open a session:*WinRM*'
        Should -Invoke -ModuleName PSBar -CommandName Invoke-Command -Times 1 -Exactly -ParameterFilter {
            ($ScriptBlock.ToString() -like '*Export-PSBarPendingData*') -and (@($Session).Count -eq 1) -and (@($Session)[0].ComputerName -eq 'PSBAR-CAFE')
        }
    }

    It 'writes a SyncLog row for a host that fails: Running first, then the final status' {
        Mock -ModuleName PSBar -CommandName New-PSSession -MockWith { Write-ConnectionError -ComputerName 'PSBAR-AFD1' }

        $null = Sync-PSBarData -ComputerName 'PSBAR-AFD1' 2>$null

        Should -Invoke -ModuleName PSBar -CommandName Invoke-PSBarQuery -Times 1 -Exactly -ParameterFilter {
            ($Query -like "INSERT INTO SyncLog*'Running'*") -and ($SqlParameters.LocationId -eq $locationIds['PSBAR-AFD1'])
        }
        Should -Invoke -ModuleName PSBar -CommandName Invoke-PSBarQuery -Times 1 -Exactly -ParameterFilter {
            ($Query -like '*UPDATE SyncLog*') -and ($SqlParameters.Status -eq 'Unreachable') -and ($SqlParameters.Message -like '*WinRM*')
        }
    }

    It 'gives Failed with a SyncLog row when saving centrally fails, and does not confirm' {
        Set-ExportAnswer -ComputerName 'PSBAR-CAFE' -Answer @(New-ExportAnswer -ComputerName 'PSBAR-CAFE' -Counts 1)
        Mock -ModuleName PSBar -CommandName Merge-PSBarPendingData -MockWith {
            throw 'Merging the data of PSBAR-CAFE failed; nothing was saved. database is locked'
        }

        $result = Sync-PSBarData -ComputerName 'PSBAR-CAFE'

        $result.Status | Should -Be 'Failed'
        $result.Message | Should -BeLike '*stay open on the host*database is locked*'
        Should -Invoke -ModuleName PSBar -CommandName Invoke-Command -Times 0 -Exactly -ParameterFilter {
            $ScriptBlock.ToString() -like '*Complete-PSBarSync*'
        }
        Should -Invoke -ModuleName PSBar -CommandName Invoke-PSBarQuery -Times 1 -Exactly -ParameterFilter {
            ($Query -like '*UPDATE SyncLog*') -and ($SqlParameters.Status -eq 'Failed')
        }
    }

    It 'gives Failed for a host without a Location row, without contacting it' {
        Mock -ModuleName PSBar -CommandName Invoke-PSBarQuery -ParameterFilter { $Query -like '*FROM Location*' } -MockWith { $null }

        $result = Sync-PSBarData -ComputerName 'PSBAR-NEW'

        $result.Status | Should -Be 'Failed'
        $result.Message | Should -BeLike '*no Location for PSBAR-NEW*Install-PSBar*'
        Should -Invoke -ModuleName PSBar -CommandName New-PSSession -Times 0 -Exactly
    }

    It 'gives PendingConfirmation when the host does not confirm, and stops that host' {
        Set-ExportAnswer -ComputerName 'PSBAR-CAFE' -Answer @(
            New-ExportAnswer -ComputerName 'PSBAR-CAFE' -Counts 1 -HasMore $true
            New-ExportAnswer -ComputerName 'PSBAR-CAFE' -Counts 1
        )
        Mock -ModuleName PSBar -CommandName Invoke-Command -RemoveParameterType Session `
             -ParameterFilter { $ScriptBlock.ToString() -like '*Complete-PSBarSync*' } -MockWith {
            [PSCustomObject]@{ Success = $false; Error = 'database is locked'; CountsUpdated = 0; DeliveriesUpdated = 0 }
        }

        $result = Sync-PSBarData -ComputerName 'PSBAR-CAFE'

        $result.Status | Should -Be 'PendingConfirmation'
        $result.CountsPulled | Should -Be 1
        $result.Message | Should -BeLike '*did not confirm*database is locked*next sync*'
        Should -Invoke -ModuleName PSBar -CommandName Invoke-Command -Times 1 -Exactly -ParameterFilter {
            $ScriptBlock.ToString() -like '*Export-PSBarPendingData*'
        }
    }

    It 'also gives PendingConfirmation when the connection breaks during the confirmation' {
        Set-ExportAnswer -ComputerName 'PSBAR-CAFE' -Answer @(New-ExportAnswer -ComputerName 'PSBAR-CAFE' -Counts 1)
        Mock -ModuleName PSBar -CommandName Invoke-Command -RemoveParameterType Session `
             -ParameterFilter { $ScriptBlock.ToString() -like '*Complete-PSBarSync*' } -MockWith {
            throw 'The session state is Broken.'
        }

        $result = Sync-PSBarData -ComputerName 'PSBAR-CAFE'

        $result.Status | Should -Be 'PendingConfirmation'
        $result.Message | Should -BeLike '*Broken*'
    }

    It 'runs another round while the host has more (HasMore)' {
        Set-ExportAnswer -ComputerName 'PSBAR-CAFE' -Answer @(
            New-ExportAnswer -ComputerName 'PSBAR-CAFE' -Counts 2 -HasMore $true
            New-ExportAnswer -ComputerName 'PSBAR-CAFE' -Counts 1
        )

        $result = Sync-PSBarData -ComputerName 'PSBAR-CAFE'

        $result.Status | Should -Be 'Synced'
        $result.CountsPulled | Should -Be 3
        $result.Message | Should -BeLike '*in 2 round(s)*'
        Should -Invoke -ModuleName PSBar -CommandName Invoke-Command -Times 2 -Exactly -ParameterFilter {
            ($ScriptBlock.ToString() -like '*Export-PSBarPendingData*') -and ($ArgumentList[0] -eq 500)
        }
        Should -Invoke -ModuleName PSBar -CommandName Invoke-Command -Times 2 -Exactly -ParameterFilter {
            $ScriptBlock.ToString() -like '*Complete-PSBarSync*'
        }
    }

    It 'stops after 20 rounds with PartiallySynced; the rest comes with the next sync' {
        Set-ExportAnswer -ComputerName 'PSBAR-CAFE' -Answer @(
            for ($i = 0; $i -lt 25; $i++) { New-ExportAnswer -ComputerName 'PSBAR-CAFE' -Counts 1 -HasMore $true }
        )

        $result = Sync-PSBarData -ComputerName 'PSBAR-CAFE'

        $result.Status | Should -Be 'PartiallySynced'
        $result.CountsPulled | Should -Be 20
        $result.Message | Should -BeLike '*Stopped after 20 rounds*'
        Should -Invoke -ModuleName PSBar -CommandName Invoke-Command -Times 20 -Exactly -ParameterFilter {
            $ScriptBlock.ToString() -like '*Export-PSBarPendingData*'
        }
        # One final status: the SyncLog row is updated once.
        Should -Invoke -ModuleName PSBar -CommandName Invoke-PSBarQuery -Times 1 -Exactly -ParameterFilter {
            $Query -like '*UPDATE SyncLog*'
        }
    }

    It 'gives PartiallySynced for rejected rows and counts each rejected row once' {
        Set-ExportAnswer -ComputerName 'PSBAR-CAFE' -Answer @(New-ExportAnswer -ComputerName 'PSBAR-CAFE' -Counts 1)
        Mock -ModuleName PSBar -CommandName Merge-PSBarPendingData -MockWith {
            [PSCustomObject]@{
                AcceptedCountIds = [string[]]@(); AcceptedDeliveryIds = [string[]]@()
                Rejected = @([PSCustomObject]@{ Id = 'cccccccc-0000-0000-0000-000000000001'; Type = 'StockCount'; Reason = 'unknown product(s): x' })
                CountsInserted = 0; CountsAlreadyPresent = 0; DeliveriesInserted = 0; DeliveriesAlreadyPresent = 0; RowsRejected = 1
            }
        }

        $result = Sync-PSBarData -ComputerName 'PSBAR-CAFE'

        $result.Status | Should -Be 'PartiallySynced'
        $result.RowsRejected | Should -Be 1
        $result.Message | Should -BeLike '*1 row(s) were rejected*unknown product*'
        # Nothing accepted, so nothing to confirm.
        Should -Invoke -ModuleName PSBar -CommandName Invoke-Command -Times 0 -Exactly -ParameterFilter {
            $ScriptBlock.ToString() -like '*Complete-PSBarSync*'
        }
        Should -Invoke -ModuleName PSBar -CommandName Invoke-PSBarQuery -Times 1 -Exactly -ParameterFilter {
            ($Query -like '*UPDATE SyncLog*') -and ($SqlParameters.Status -eq 'PartiallySynced') -and ($SqlParameters.RowsRejected -eq 1)
        }
    }

    It 'warns about a clock difference above the threshold and keeps the data as it is' {
        Set-ExportAnswer -ComputerName 'PSBAR-CAFE' -Answer @(New-ExportAnswer -ComputerName 'PSBAR-CAFE' -Counts 1 -SkewSeconds 300)

        $result = Sync-PSBarData -ComputerName 'PSBAR-CAFE'

        $result.Status | Should -Be 'Synced'
        $result.ClockSkewSeconds | Should -BeGreaterThan 120
        $result.Message | Should -BeLike '*Clock: PSBAR-CAFE differs*threshold 120 s*'
        Should -Invoke -ModuleName PSBar -CommandName Write-PSBarLog -ParameterFilter {
            ($Level -eq 'Warning') -and ($Message -like '*Clock*')
        }
        Should -Invoke -ModuleName PSBar -CommandName Invoke-PSBarQuery -Times 1 -Exactly -ParameterFilter {
            ($Query -like '*UPDATE SyncLog*') -and ([int]$SqlParameters.ClockSkewSec -gt 120)
        }
    }

    It 'gives no clock warning below the threshold' {
        Set-ExportAnswer -ComputerName 'PSBAR-CAFE' -Answer @(New-ExportAnswer -ComputerName 'PSBAR-CAFE' -Counts 1 -SkewSeconds -60)

        $result = Sync-PSBarData -ComputerName 'PSBAR-CAFE'

        $result.ClockSkewSeconds | Should -BeLessThan 0
        $result.Message | Should -Not -BeLike '*Clock*'
    }

    It 'still pulls the data when the catalog cannot be loaded, with a note in Message' {
        Set-ExportAnswer -ComputerName 'PSBAR-CAFE' -Answer @(New-ExportAnswer -ComputerName 'PSBAR-CAFE' -Counts 1)
        Mock -ModuleName PSBar -CommandName Invoke-Command -RemoveParameterType Session `
             -ParameterFilter { $ScriptBlock.ToString() -like '*Import-PSBarCatalog*' } -MockWith {
            [PSCustomObject]@{ PSComputerName = 'PSBAR-CAFE'; Success = $false; Error = 'the catalog is invalid'; Summary = '' }
        }

        $result = Sync-PSBarData -ComputerName 'PSBAR-CAFE'

        $result.Status | Should -Be 'Synced'
        $result.Message | Should -BeLike '*catalog was not loaded*the catalog is invalid*'
    }

    It 'does not push the catalog with -SkipCatalog' {
        $null = Sync-PSBarData -ComputerName 'PSBAR-CAFE' -SkipCatalog

        Should -Invoke -ModuleName PSBar -CommandName Get-PSBarCatalog -Times 0 -Exactly
        Should -Invoke -ModuleName PSBar -CommandName Invoke-Command -Times 0 -Exactly -ParameterFilter {
            $ScriptBlock.ToString() -like '*Import-PSBarCatalog*'
        }
    }
}
