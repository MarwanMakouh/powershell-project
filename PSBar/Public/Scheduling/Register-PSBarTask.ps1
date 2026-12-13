function Register-PSBarTask {
    <#
    .SYNOPSIS
        Registers a PSBar scheduled task, or brings it up to date.

    .DESCRIPTION
        Needs administrator rights and the Admin role. Registers one of the
        two scheduled tasks in the task folder \PSBar\ (see
        Get-PSBarTaskDefinition):

          DailyRun     only on the central host. Runs Invoke-PSBarScheduledRun
                       daily at ScheduleTime as the ServiceAccount of the
                       configuration, with its password stored by Task
                       Scheduler (-Credential). Not as S4U: an S4U task has no
                       network credentials, so its remoting to the bar
                       locations would fail. Such a task logs the account on
                       as a batch job, so the ServiceAccount gets the user
                       right "Log on as a batch job" on this computer
                       (Grant-PSBarBatchLogonRight): without it the task does
                       not start (0x80070569). It gets no other right and does
                       not become an administrator.
                       A group managed service account (version 1.3.0), a
                       ServiceAccount whose name ends with $ such as
                       'BAR\gmsa-psbar$', needs no password: the task gets a
                       principal with LogonType Password and no password,
                       and Windows retrieves the password of the gMSA from
                       the domain controllers when the task starts. It also
                       gets the right "Log on as a batch job". -Credential is
                       not needed; given anyway, it is ignored with a
                       warning.
                       For DailyRun the ServiceAccount also gets, on this
                       host, Modify on the folders the nightly run writes to
                       (DataPath, LogPath, ExportPath and
                       $env:ProgramData\PSBar\runs, Grant-PSBarServiceAccess),
                       and the secrets folder is limited to SYSTEM,
                       Administrators and the ServiceAccount when it exists.
                       Initialize-PSBarCentral does the same, but it is not
                       the way to change the ServiceAccount of a configured
                       host (with -Force it rewrites the Mail settings), so
                       after Set-PSBarConfig -ServiceAccount this is where the
                       new account gets its rights.
          Maintenance  on every host. Runs Invoke-PSBarMaintenance as SYSTEM,
                       daily one hour after ScheduleTime. Install-PSBar
                       registers it on every bar location.

        The action starts $env:ProgramData\PSBar\bin\Invoke-PSBarTask.ps1,
        which imports PSBar, runs the command and passes its exit code on
        (0, 1 or 2), so Task Scheduler shows the real result. The script runs
        without -ExecutionPolicy Bypass: a local script may run under
        RemoteSigned. Because it also runs as SYSTEM, the bin folder only lets
        SYSTEM and Administrators write; Users may only read it.

        The task imports PSBar by name, as SYSTEM or the service account, so
        PSBar must be installed for all users in
        $env:ProgramFiles\WindowsPowerShell\Modules\PSBar\<version>: with
        Initialize-PSBarCentral -InstallModule on the central host, with
        Install-PSBar on a bar location. Otherwise it stops with an error.

        Idempotent: a task with the same action, time, account, logon type,
        run level and time limit, and an unchanged script, is left alone
        ('Unchanged'); then no -Credential is needed. Switching the
        ServiceAccount between a user account and a gMSA changes the account,
        so the task is registered again ('Updated'). A task that differs is
        registered again ('Updated'). -Force registers it again anyway, for
        example after the password of the service account changed.

        Warns when the execution policy of the computer is Restricted or
        AllSigned, because then the script cannot run. Supports -WhatIf and
        -Confirm.

        Returns one PSBar.TaskRegistration object with Type, TaskPath,
        TaskName, Account, Time, Status (Created, Updated or Unchanged),
        ScriptPath and, for DailyRun, BatchLogonRight (Added or Unchanged)
        and ServiceAccess (how many rights on the folders were added).

    .PARAMETER Type
        DailyRun or Maintenance.

    .PARAMETER Credential
        DailyRun only: the ServiceAccount and its password, for example
        Get-Credential -UserName 'BAR\svc-psbar'. Needed when the task is
        created or changed. The password is given to Task Scheduler and never
        written anywhere by PSBar. Not needed, and ignored with a warning,
        when the ServiceAccount is a gMSA.

    .PARAMETER Force
        Register the task again, also when it is unchanged.

    .EXAMPLE
        Register-PSBarTask -Type DailyRun -Credential (Get-Credential -UserName 'BAR\svc-psbar' -Message 'Password of svc-psbar')

        Registers the nightly run on the central host.

    .EXAMPLE
        Register-PSBarTask -Type DailyRun

        With ServiceAccount 'BAR\gmsa-psbar$' in the configuration: registers
        the nightly run as the gMSA, without a password.

    .EXAMPLE
        Register-PSBarTask -Type Maintenance -WhatIf

        Shows what would be registered for the maintenance of this host.

    .NOTES
        Role:     Admin, and administrator rights.
        Runs on:  DailyRun: the central host. Maintenance: any host.
        Changes:  The scheduled task, the script in
                  $env:ProgramData\PSBar\bin and, for DailyRun, the right
                  "Log on as a batch job" of the ServiceAccount.

        Check the task afterwards with Get-PSBarHostStatus, or for every
        host with Test-PSBarEndpoint -IncludeCentral.

    .LINK
        about_PSBar
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType('PSBar.TaskRegistration')]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateSet('DailyRun', 'Maintenance')]
        [string]$Type,

        [ValidateNotNull()]
        [pscredential]$Credential,

        [switch]$Force
    )

    # --- Conditions ------------------------------------------------------------------------
    if (-not (Test-PSBarAdministrator)) {
        throw 'Register-PSBarTask needs administrator rights: start PowerShell with "Run as administrator".'
    }
    Assert-PSBarPermission -Role Admin
    $config = Get-PSBarConfig -ErrorAction Stop
    if ($Type -eq 'DailyRun') {
        Assert-PSBarHostRole -HostRole Central -Reason 'The nightly run (DailyRun) runs on the central host.'
        if ([string]::IsNullOrWhiteSpace([string]$config.ServiceAccount)) {
            throw 'The configuration has no ServiceAccount. Add it (Initialize-PSBarCentral -ServiceAccount) before registering the DailyRun task.'
        }
    }

    # The task imports PSBar by name: it must be installed for all users.
    $version = [string](Import-PowerShellDataFile -Path (Join-Path -Path $script:PSBarModuleRoot -ChildPath 'PSBar.psd1') -ErrorAction Stop).ModuleVersion
    $moduleFolder = Join-Path -Path $env:ProgramFiles -ChildPath "WindowsPowerShell\Modules\PSBar\$version"
    if (-not (Test-Path -LiteralPath (Join-Path -Path $moduleFolder -ChildPath 'PSBar.psd1') -PathType Leaf)) {
        throw ("PSBar $version is not installed in $moduleFolder, so the scheduled task (which runs as $(if ($Type -eq 'DailyRun') { $config.ServiceAccount } else { 'SYSTEM' })) " +
               'would not find it. Install it first: Initialize-PSBarCentral -InstallModule on the central host, Install-PSBar for a bar location.')
    }

    $definition = Get-PSBarTaskDefinition -Type $Type -Config $config

    # A gMSA has no password to give: Windows retrieves it from AD.
    $isGmsa = ($Type -eq 'DailyRun') -and (Test-PSBarGmsaAccount -Account $definition.Account)
    if ($isGmsa -and ($null -ne $Credential)) {
        Write-Warning ("-Credential is ignored: the ServiceAccount $($definition.Account) is a group managed service account (gMSA), " +
                       'whose password Windows retrieves from the domain controllers.')
        # Not set to $null: [ValidateNotNull()] would refuse that. The gMSA
        # branches below simply do not use it.
    }

    # A task with a stored password logs the account on as a batch job: give it
    # that right, also for a task that exists already.
    $batchLogon = $null
    $serviceAccess = $null
    if ($Type -eq 'DailyRun') {
        $granted = Grant-PSBarBatchLogonRight -Account $definition.Account -ErrorAction Stop
        if ($null -ne $granted) { $batchLogon = $granted.Change }

        # The folders the nightly run writes to, and the secrets folder: also
        # for a ServiceAccount that was just changed with Set-PSBarConfig.
        $folders = @(@($config.DataPath, $config.LogPath, $config.ExportPath) | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) }) +
                   (Join-Path -Path $env:ProgramData -ChildPath 'PSBar\runs')
        try {
            $rights = @(Grant-PSBarServiceAccess -Account $definition.Account -Path $folders -ErrorAction Stop)
            $secretFolder = Get-PSBarSecretPath
            if (Test-Path -LiteralPath $secretFolder -PathType Container) {
                $null = Set-PSBarSecretFolderPermission -Path $secretFolder -ServiceAccount $definition.Account -ErrorAction Stop
            }
        }
        catch {
            throw "Giving the ServiceAccount $($definition.Account) its rights on this host failed: $($_.Exception.Message)"
        }
        $added = @($rights | Where-Object { $_.Change -eq 'Added' }).Count
        $serviceAccess = "$added right(s) added, $($rights.Count - $added) already in place"
    }

    $policy = [string](Get-ExecutionPolicy -Scope MachinePolicy)
    if ($policy -eq 'Undefined') { $policy = [string](Get-ExecutionPolicy -Scope LocalMachine) }
    if (@('Restricted', 'AllSigned') -contains $policy) {
        Write-Warning ("The execution policy of this computer is $policy, so the script of the task cannot run. " +
                       'Set it to RemoteSigned (Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope LocalMachine) or allow it through group policy.')
    }

    # --- The script, in a folder that only administrators can change ---------------------------
    $scriptText = @'
# PSBar: the script of the scheduled tasks DailyRun and Maintenance.
# Written by Register-PSBarTask; changes here are overwritten.
param (
    [Parameter(Mandatory = $true)]
    [ValidateSet('DailyRun', 'Maintenance')]
    [string]$Type
)
$ErrorActionPreference = 'Stop'
try {
    Import-Module -Name PSBar
    if ($Type -eq 'DailyRun') { $null = Invoke-PSBarScheduledRun } else { $null = Invoke-PSBarMaintenance }
    # 0 Success, 1 CompletedWithWarnings, 2 Failed: Task Scheduler shows it as the last run result.
    exit $LASTEXITCODE
}
catch {
    # PSBar could not even start (for example the module is missing): note it and report 2.
    try {
        $folder = Join-Path -Path $env:ProgramData -ChildPath 'PSBar\runs'
        if (-not (Test-Path -Path $folder)) { $null = New-Item -Path $folder -ItemType Directory -Force }
        $line = '{0} {1} failed: {2}' -f [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ'), $Type, $_.Exception.Message
        Add-Content -Path (Join-Path -Path $folder -ChildPath 'task-errors.log') -Value $line
    }
    catch {
        $null = $_
    }
    exit 2
}
'@
    $binFolder = Split-Path -Path $definition.ScriptPath -Parent
    $scriptChanged = $true
    if (Test-Path -LiteralPath $definition.ScriptPath -PathType Leaf) {
        $scriptChanged = ((Get-Content -LiteralPath $definition.ScriptPath -Raw) -replace "`r`n", "`n").Trim() -cne ($scriptText -replace "`r`n", "`n").Trim()
    }
    if ($PSCmdlet.ShouldProcess($binFolder, 'Write the task script and allow only SYSTEM and Administrators to change it')) {
        if (-not (Test-Path -LiteralPath $binFolder -PathType Container)) {
            $null = New-Item -Path $binFolder -ItemType Directory -Force -Confirm:$false -ErrorAction Stop
        }
        # SYSTEM and Administrators: full control; Users (also the service account): read and run.
        $null = Set-PSBarProtectedFolder -Path $binFolder -Confirm:$false -ErrorAction Stop -Rule ([ordered]@{
                'S-1-5-18'     = 'FullControl'
                'S-1-5-32-544' = 'FullControl'
                'S-1-5-32-545' = 'ReadAndExecute'
            })
        if ($scriptChanged) {
            # UTF-8 with BOM: Windows PowerShell 5.1 reads a script without BOM as ANSI.
            [IO.File]::WriteAllText($definition.ScriptPath, $scriptText, (New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $true))
        }
    }

    # --- Compare with the task that is there ------------------------------------------------------
    $existing = Get-ScheduledTask -TaskPath $definition.TaskPath -TaskName $definition.TaskName -ErrorAction SilentlyContinue
    $same = $false
    if ($null -ne $existing) {
        $action  = @($existing.Actions) | Select-Object -First 1
        $trigger = @($existing.Triggers) | Select-Object -First 1
        $time = $null
        if ($trigger -and $trigger.StartBoundary) {
            $time = ([DateTime]::Parse([string]$trigger.StartBoundary, [Globalization.CultureInfo]::InvariantCulture)).ToString('HH:mm')
        }
        # Task Scheduler may store 'BAR\svc-psbar' as 'svc-psbar', and SYSTEM as 'SYSTEM': compare the name part.
        $userName = ([string]$existing.Principal.UserId).Split('\')[-1]
        $same = (@($existing.Actions).Count -eq 1) -and (@($existing.Triggers).Count -eq 1) -and
                ([string]$action.Execute -eq $definition.Execute) -and ([string]$action.Arguments -eq $definition.Arguments) -and
                ($time -eq $definition.Time) -and ([int]$trigger.DaysInterval -eq 1) -and
                ($userName -eq $definition.Account.Split('\')[-1]) -and
                ([string]$existing.Principal.LogonType -eq $definition.LogonType) -and
                ([string]$existing.Principal.RunLevel -eq $definition.RunLevel) -and
                ([string]$existing.Settings.ExecutionTimeLimit -eq $definition.TimeLimit)
    }

    $result = [PSCustomObject]@{
        PSTypeName      = 'PSBar.TaskRegistration'
        Type            = $Type
        TaskPath        = $definition.TaskPath
        TaskName        = $definition.TaskName
        Account         = $definition.Account
        Time            = $definition.Time
        Status          = 'Unchanged'
        ScriptPath      = $definition.ScriptPath
        BatchLogonRight = $batchLogon
        ServiceAccess   = $serviceAccess
    }
    if ($same -and -not $scriptChanged -and -not $Force) {
        Write-Verbose "The task $($definition.TaskPath)$($definition.TaskName) is up to date."
        return $result
    }

    # --- Register (again) --------------------------------------------------------------------------
    if (($Type -eq 'DailyRun') -and -not $isGmsa) {
        if ($null -eq $Credential) {
            throw "The DailyRun task must be $(if ($existing) { 'updated' } else { 'created' }): give -Credential for $($definition.Account) (Get-Credential -UserName '$($definition.Account)')."
        }
        if ($Credential.UserName -ne $definition.Account) {
            throw "-Credential is for '$($Credential.UserName)', but the ServiceAccount of the configuration is '$($definition.Account)'."
        }
    }
    $verb = 'Create'
    if ($null -ne $existing) { $verb = 'Update' }
    if (-not $PSCmdlet.ShouldProcess("$($definition.TaskPath)$($definition.TaskName)", "$verb the scheduled task: daily at $($definition.Time) as $($definition.Account)")) {
        return
    }

    $taskAction   = New-ScheduledTaskAction -Execute $definition.Execute -Argument $definition.Arguments
    $taskTrigger  = New-ScheduledTaskTrigger -Daily -At $definition.Time
    $taskSettings = New-ScheduledTaskSettingsSet -StartWhenAvailable -MultipleInstances IgnoreNew -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
                        -ExecutionTimeLimit ([System.Xml.XmlConvert]::ToTimeSpan($definition.TimeLimit))
    $register = @{
        TaskPath    = $definition.TaskPath
        TaskName    = $definition.TaskName
        Action      = $taskAction
        Trigger     = $taskTrigger
        Settings    = $taskSettings
        Description = "PSBar $Type. Registered by Register-PSBarTask; runs $($definition.ScriptPath)."
        Force       = $true
        ErrorAction = 'Stop'
    }
    if ($isGmsa) {
        # LogonType Password without a password: Task Scheduler retrieves the
        # password of the gMSA when the task starts, so the task also has
        # network credentials for the remoting.
        $register['Principal'] = New-ScheduledTaskPrincipal -UserId $definition.Account -LogonType Password -RunLevel $definition.RunLevel
    }
    elseif ($Type -eq 'DailyRun') {
        # With the stored password: the task gets network credentials for the remoting.
        $register['User']     = $Credential.UserName
        $register['Password'] = $Credential.GetNetworkCredential().Password
        $register['RunLevel'] = $definition.RunLevel
    }
    else {
        $register['Principal'] = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
    }
    try {
        $null = Register-ScheduledTask @register
    }
    catch {
        throw "Registering the task $($definition.TaskPath)$($definition.TaskName) failed: $($_.Exception.Message)"
    }

    $result.Status = 'Created'
    if ($null -ne $existing) { $result.Status = 'Updated' }
    Write-PSBarLog -Message "Register-PSBarTask: $($result.Status) $($definition.TaskPath)$($definition.TaskName), daily at $($definition.Time) as $($definition.Account)." -Level Info
    $result
}
