#Requires -Version 5.1
<#
.SYNOPSIS
    Shows the whole PSBar flow step by step, from the central host.

.DESCRIPTION
    Run it on PSBAR-CENTRAL, in a PowerShell session of an account with the
    PSBar role Admin (or Manager) that may also count on the bar location
    (the roles are hierarchical, so Admin is enough). Every step first says in
    one sentence what is going to happen, then does it and shows the result,
    and then waits for Enter:

      1. the status of the bar locations           Test-PSBarEndpoint
      2. a stock count on the bar location         New-PSBarStockCount, remote
      3. synchronization                           Sync-PSBarData
      4. consumption                               Get-PSBarConsumption
      5. order proposal                            Get-PSBarOrderProposal
      6. export                                    Export-PSBarOrderProposal
      7. daily report                              Invoke-PSBarScheduledRun
      8. status of the scheduled tasks             Test-PSBarEndpoint -IncludeCentral

    The stock count of step 2 is made from the current stock of the bar
    location: every product a little lower, as if the bar sold some of it.
    Products that were never counted get 24. So the demo changes data: it
    adds one stock count on the bar location. Reset the lab to a checkpoint
    with lab\Reset-PSBarLab.ps1 to start again from the same state.

    A step that fails shows its error; the demo then goes on with the next
    step after Enter.

    For a consumption with history, run lab\New-PSBarDemoHistory.ps1 once
    before the first demo.

.PARAMETER ComputerName
    The bar location for the stock count. Default: PSBAR-CAFE.

.PARAMETER ExportPath
    Folder for the export of step 6. Default: ExportPath of the configuration.

.PARAMETER NoPause
    Do not wait for Enter between the steps, for example for a test run.

.EXAMPLE
    .\demo\Start-PSBarDemo.ps1

    Runs the demo with PSBAR-CAFE, with a pause after every step.

.EXAMPLE
    .\demo\Start-PSBarDemo.ps1 -ComputerName PSBAR-AFD1 -NoPause

    Runs the whole demo with the other bar location, without pauses.
#>
[CmdletBinding()]
param (
    [ValidateNotNullOrEmpty()]
    [string]$ComputerName = 'PSBAR-CAFE',

    [ValidateNotNullOrEmpty()]
    [string]$ExportPath,

    [switch]$NoPause
)

$ErrorActionPreference = 'Stop'
$stepCount = 8

# --- Helpers ------------------------------------------------------------------------------
function Show-DemoText {
    [CmdletBinding()]
    param ([string]$Text)
    Write-Information -MessageData $Text -InformationAction Continue
}

# Shows the title and the sentence, runs the step, shows an error without
# stopping the demo, and waits for Enter.
function Invoke-DemoStep {
    [CmdletBinding()]
    param ([int]$Number, [string]$Title, [string]$Explanation, [scriptblock]$Action)
    Show-DemoText -Text ''
    Show-DemoText -Text ('=' * 78)
    Show-DemoText -Text ('Stap {0}/{1}: {2}' -f $Number, $stepCount, $Title)
    Show-DemoText -Text $Explanation
    Show-DemoText -Text ('=' * 78)
    try {
        & $Action | Out-Host
    }
    catch {
        Show-DemoText -Text "Deze stap gaf een fout: $($_.Exception.Message)"
    }
    if (-not $NoPause) {
        $null = Read-Host -Prompt 'Druk op Enter'
    }
}

# --- Checks -------------------------------------------------------------------------------
if (-not (Get-Module -Name PSBar)) {
    Import-Module -Name PSBar -ErrorAction Stop
}
$config = Get-PSBarConfig -ErrorAction Stop
if ($config.HostRole -ne 'Central') {
    throw 'Start the demo on the central host (HostRole Central).'
}
$endpoint = @($config.Endpoints | Where-Object { $_.HostName -eq $ComputerName }) | Select-Object -First 1
if ($null -eq $endpoint) {
    throw "$ComputerName is not in Endpoints of the configuration."
}
$locationName = [string]$endpoint.LocationName
if (-not $PSBoundParameters.ContainsKey('ExportPath')) {
    $ExportPath = Join-Path -Path ([string]$config.ExportPath) -ChildPath 'demo'
}
$exportFormat = 'Csv'
if (Get-Module -Name ImportExcel -ListAvailable) { $exportFormat = 'Excel' }

Show-DemoText -Text "PSBar demo: centrale host $env:COMPUTERNAME, verbruikspunt $ComputerName ($locationName)."
if (-not $NoPause) { $null = Read-Host -Prompt 'Druk op Enter om te beginnen' }

# --- 1. Status -----------------------------------------------------------------------------
Invoke-DemoStep -Number 1 -Title 'Status van de verbruikspunten' `
    -Explanation 'De centrale host controleert elk verbruikspunt via remoting: bereikbaar, versie, database, klok en laatste synchronisatie.' `
    -Action {
        Test-PSBarEndpoint | Format-Table HostName, Status, InstalledVersion, ClockSkewSeconds, LastSyncUtc, @{ Name = 'Issues'; Expression = { @($_.Issues).Count } } -AutoSize
    }

# --- 2. Stock count on the bar location ---------------------------------------------------
Invoke-DemoStep -Number 2 -Title "Een telling op $ComputerName" `
    -Explanation "Op $ComputerName wordt een telling bewaard in de lokale database, alsof de barmedewerker net geteld heeft." `
    -Action {
        Invoke-Command -ComputerName $ComputerName -ScriptBlock {
            Import-Module -Name PSBar -ErrorAction Stop
            $random = New-Object -TypeName System.Random
            $lines = foreach ($item in @(Get-PSBarStock -WarningAction SilentlyContinue)) {
                $current = 24
                if ($null -ne $item.CurrentStock) { $current = [int]$item.CurrentStock }
                # Sold since the last count: up to 30 percent of the stock.
                $sold = $random.Next(0, [int][math]::Ceiling($current * 0.3) + 1)
                [PSCustomObject]@{ ProductId = $item.ProductId; Quantity = [math]::Max(0, $current - $sold) }
            }
            $lines | New-PSBarStockCount
        } | Format-List Location, CountedUtc, CountedBy, LineCount, SyncedUtc
    }

# --- 3. Synchronization -------------------------------------------------------------------
Invoke-DemoStep -Number 3 -Title 'Synchronisatie' `
    -Explanation 'De centrale host stuurt de catalogus, haalt de nieuwe tellingen en leveringen op en laat het verbruikspunt ze als gesynchroniseerd markeren.' `
    -Action {
        Sync-PSBarData | Format-Table HostName, Status, CountsPulled, DeliveriesPulled, RowsRejected, ClockSkewSeconds, DurationSeconds -AutoSize
    }

# --- 4. Consumption -----------------------------------------------------------------------
Invoke-DemoStep -Number 4 -Title "Verbruik in $locationName" `
    -Explanation 'Uit elke twee opeenvolgende tellingen en de leveringen ertussen berekent PSBar het gemiddelde verbruik per dag; anomalieen tellen niet mee.' `
    -Action {
        Get-PSBarConsumption -Location $locationName -WarningAction SilentlyContinue |
            Sort-Object -Property AvgPerDay -Descending |
            Select-Object -First 10 |
            Format-Table Product, AvgPerDay, TotalConsumed, DaysCovered, AnomalyCount -AutoSize
    }

# --- 5. Order proposal --------------------------------------------------------------------
$script:proposal = @()
Invoke-DemoStep -Number 5 -Title 'Bestelvoorstel' `
    -Explanation 'Per product en locatie: wat moet er besteld worden zodat de voorraad volstaat tot de volgende levering, afgerond op hele verpakkingen.' `
    -Action {
        $script:proposal = @(Get-PSBarOrderProposal -WarningAction SilentlyContinue)
        $script:proposal | Format-Table Supplier, Location, Product, CurrentStock, AvgPerDay, Packs, OrderQuantity, Reason -AutoSize
        "$($script:proposal.Count) bestelregels."
    }

# --- 6. Export ----------------------------------------------------------------------------
Invoke-DemoStep -Number 6 -Title 'Export' `
    -Explanation "Het bestelvoorstel wordt weggeschreven als $exportFormat, per leverancier, in $ExportPath." `
    -Action {
        if ($script:proposal.Count -eq 0) { return 'Geen bestelregels om weg te schrijven.' }
        $script:proposal | Export-PSBarOrderProposal -Path $ExportPath -Format $exportFormat -Force | Format-Table Name, Length, LastWriteTime -AutoSize
    }

# --- 7. Daily report ----------------------------------------------------------------------
Invoke-DemoStep -Number 7 -Title 'Dagrapport' `
    -Explanation 'De nachtelijke run draait nu met de hand: synchronisatie, minimumvoorraad, bestelvoorstel op een voorsteldag, en het dagrapport per mail.' `
    -Action {
        $run = Invoke-PSBarScheduledRun
        $run.Steps | Format-Table Name, Status, Message -Wrap
        "Status: $($run.Status) (exitcode $($run.ExitCode))."
        $mail = $config.Mail
        if ([string]$mail['DeliveryMethod'] -eq 'PickupDirectory') {
            $folder = [Environment]::ExpandEnvironmentVariables([string]$mail['PickupDirectory'])
            $newest = Get-ChildItem -Path $folder -Filter '*.eml' -ErrorAction SilentlyContinue | Sort-Object -Property LastWriteTime -Descending | Select-Object -First 1
            if ($null -ne $newest) { "Het dagrapport staat als mail in $($newest.FullName)." }
        }
    }

# --- 8. Scheduled tasks -------------------------------------------------------------------
Invoke-DemoStep -Number 8 -Title 'Status van de geplande taken' `
    -Explanation 'Voor elke host: staat de geplande taak klaar, wanneer liep ze het laatst, met welk resultaat, en wanneer was de laatste back-up.' `
    -Action {
        Test-PSBarEndpoint -IncludeCentral | Format-Table HostName, HostRole, TaskState, LastTaskRunUtc, LastTaskResult, LastBackupUtc, Status -AutoSize
    }

Show-DemoText -Text ''
Show-DemoText -Text 'Einde van de demo.'
