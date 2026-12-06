#Requires -Version 5.1
<#
.SYNOPSIS
    Puts every VM of the lab back to the same checkpoint, so a demo always
    starts from the same state.

.DESCRIPTION
    Run it on the Hyper-V host, as administrator. It:

      1. checks, before it changes anything, that every VM exists and has a
         checkpoint with the name in -CheckpointName; one missing VM or
         checkpoint stops the script without touching any VM
      2. turns every running VM off (the current state is thrown away anyway)
      3. applies the checkpoint to every VM with Restore-VMSnapshot
      4. starts DC01 first and waits until its heartbeat is OK, then starts
         the other VMs and waits for them too (skipped with -NoStart)

    All VMs go back to the SAME checkpoint on purpose. A domain member and the
    domain controller share a secret: the password of the computer account.
    Windows changes it every 30 days. When only one of them goes back in time,
    that secret no longer matches and the member loses its trust with the
    domain. Old Kerberos tickets inside a VM also go back with it, so they
    match the restored domain controller.

    After a checkpoint was applied, the clock of a VM is the time of the
    checkpoint until the Hyper-V time synchronization corrects it, usually
    within a minute of starting. Run lab\Test-PSBarLab.ps1 afterwards to check
    the lab.

    The checkpoint is made beforehand, for example when the lab is ready for
    the demo:

      Get-VM -Name DC01, PSBAR-CENTRAL, PSBAR-CAFE, PSBAR-AFD1 | Checkpoint-VM -SnapshotName 'Demo'

    ConfirmImpact is High: it asks for confirmation (once per VM) unless
    -Confirm:$false is given, because everything that happened in the VMs
    since the checkpoint is lost. Supports -WhatIf.

    Returns one object per VM with VMName, Checkpoint, CheckpointCreated,
    State and Heartbeat.

.PARAMETER CheckpointName
    Name of the checkpoint, the same on every VM.

.PARAMETER VMName
    The VMs of the lab. Default: DC01, PSBAR-CENTRAL, PSBAR-CAFE and
    PSBAR-AFD1. A VM whose name starts with DC is started first.

.PARAMETER NoStart
    Leave the VMs off after the checkpoint is applied.

.PARAMETER TimeoutSeconds
    How long to wait for the heartbeat of a VM after starting it (30-1800).
    Default: 300.

.EXAMPLE
    .\lab\Reset-PSBarLab.ps1 -CheckpointName 'Demo'

    Asks for confirmation, puts all four VMs back to the checkpoint 'Demo'
    and starts them, DC01 first.

.EXAMPLE
    .\lab\Reset-PSBarLab.ps1 -CheckpointName 'Demo' -WhatIf

    Checks that every VM has the checkpoint and shows what would happen,
    without changing anything.
#>
[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
param (
    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string]$CheckpointName,

    [ValidateNotNullOrEmpty()]
    [string[]]$VMName = @('DC01', 'PSBAR-CENTRAL', 'PSBAR-CAFE', 'PSBAR-AFD1'),

    [switch]$NoStart,

    [ValidateRange(30, 1800)]
    [int]$TimeoutSeconds = 300
)

$ErrorActionPreference = 'Stop'

# --- Conditions ---------------------------------------------------------------------------
$principal = New-Object -TypeName Security.Principal.WindowsPrincipal -ArgumentList ([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Reset-PSBarLab needs administrator rights: start PowerShell with "Run as administrator".'
}
if (-not (Get-Command -Name Restore-VMSnapshot -ErrorAction SilentlyContinue)) {
    throw 'The Hyper-V module is missing. Run this script on the Hyper-V host.'
}

# --- 1. Check every VM and checkpoint before changing anything ----------------------------
$plan = New-Object -TypeName 'System.Collections.Generic.List[object]'
$problems = New-Object -TypeName 'System.Collections.Generic.List[string]'
foreach ($name in $VMName) {
    $vm = Get-VM -Name $name -ErrorAction SilentlyContinue
    if ($null -eq $vm) {
        $problems.Add("VM '$name' does not exist.")
        continue
    }
    $checkpoint = @(Get-VMSnapshot -VM $vm -Name $CheckpointName -ErrorAction SilentlyContinue)
    if ($checkpoint.Count -eq 0) {
        $problems.Add("VM '$name' has no checkpoint '$CheckpointName'.")
        continue
    }
    if ($checkpoint.Count -gt 1) {
        $problems.Add("VM '$name' has $($checkpoint.Count) checkpoints named '$CheckpointName'; rename them so the name is unique.")
        continue
    }
    $plan.Add([PSCustomObject]@{ VM = $vm; Checkpoint = $checkpoint[0] })
}
if ($problems.Count -gt 0) {
    throw ("Nothing was changed:`n  " + ($problems -join "`n  "))
}

# Domain controllers first: the other VMs need them at startup.
$ordered = @($plan | Sort-Object -Property @{ Expression = { -not ($_.VM.Name -like 'DC*') } }, @{ Expression = { $_.VM.Name } })

# --- 2 and 3. Turn off and apply the checkpoint -------------------------------------------
$restored = New-Object -TypeName 'System.Collections.Generic.List[object]'
foreach ($item in $ordered) {
    $name = $item.VM.Name
    $created = $item.Checkpoint.CreationTime.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    if (-not $PSCmdlet.ShouldProcess($name, "Turn off and apply checkpoint '$CheckpointName' of $created; everything since then is lost")) {
        continue
    }
    if ($item.VM.State -ne 'Off') {
        Write-Verbose "Turning off $name."
        Stop-VM -VM $item.VM -TurnOff -Force -Confirm:$false
    }
    Write-Verbose "Applying checkpoint '$CheckpointName' to $name."
    Restore-VMSnapshot -VMSnapshot $item.Checkpoint -Confirm:$false
    $restored.Add($item)
}

# --- 4. Start, domain controllers first ---------------------------------------------------
# Waits until the heartbeat integration service reports OK, or the timeout.
function Wait-LabHeartbeat {
    [CmdletBinding()]
    param ([string]$Name, [int]$Seconds)
    $clock = [Diagnostics.Stopwatch]::StartNew()
    while ($clock.Elapsed.TotalSeconds -lt $Seconds) {
        $heartbeat = [string](Get-VM -Name $Name).Heartbeat
        if ($heartbeat -like 'Ok*') { return $heartbeat }
        Start-Sleep -Seconds 5
    }
    [string](Get-VM -Name $Name).Heartbeat
}

if (-not $NoStart) {
    $domainControllers = @($restored | Where-Object { $_.VM.Name -like 'DC*' })
    $members           = @($restored | Where-Object { -not ($_.VM.Name -like 'DC*') })
    foreach ($group in @($domainControllers, $members)) {
        foreach ($item in $group) {
            if ((Get-VM -Name $item.VM.Name).State -ne 'Running') {
                Write-Verbose "Starting $($item.VM.Name)."
                Start-VM -Name $item.VM.Name
            }
        }
        foreach ($item in $group) {
            $heartbeat = Wait-LabHeartbeat -Name $item.VM.Name -Seconds $TimeoutSeconds
            if ($heartbeat -notlike 'Ok*') {
                Write-Warning "$($item.VM.Name) has no OK heartbeat after $TimeoutSeconds seconds (now: $heartbeat)."
            }
        }
    }
}

foreach ($item in $restored) {
    $vm = Get-VM -Name $item.VM.Name
    [PSCustomObject]@{
        VMName            = $vm.Name
        Checkpoint        = $CheckpointName
        CheckpointCreated = $item.Checkpoint.CreationTime.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
        State             = [string]$vm.State
        Heartbeat         = [string]$vm.Heartbeat
    }
}
