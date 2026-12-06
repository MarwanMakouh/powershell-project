#Requires -Version 5.1
<#
.SYNOPSIS
    Compares Send-MailMessage with System.Net.Mail.SmtpClient (SMTP and
    PickupDirectory), and records the warnings about obsolete commands.

.DESCRIPTION
    No mail server is needed: the script starts a small SMTP server on
    127.0.0.1 (a random free port) in a background runspace. It accepts every
    mail and saves it as a file, so the script can count what arrived. No
    mail leaves this computer.

    Four methods, each sending -MailCount mails:

      Send-MailMessage / Smtp             the cmdlet, to the test server
      Send-MailMessage / PickupDirectory  checked: the cmdlet has no
                                          parameter for it (recorded as not
                                          supported)
      SmtpClient / Smtp                   System.Net.Mail.SmtpClient, to the
                                          test server
      SmtpClient / PickupDirectory        SmtpClient with
                                          SpecifiedPickupDirectory: writes an
                                          .eml file, no server at all (what
                                          PSBar uses for tests and demos)

    Per method: does it work, how many mails arrived, the duration, the
    warnings PowerShell wrote while sending (PowerShell 7 marks
    Send-MailMessage as obsolete), and whether the .NET type or the cmdlet
    carries an [Obsolete] attribute.

    Run it in Windows PowerShell 5.1 and in PowerShell 7.

.PARAMETER MailCount
    Mails per method. Default: 5.

.EXAMPLE
    .\experiments\Compare-MailMethod.ps1

    Sends 5 mails per method to the local test server and to a pickup folder.

.EXAMPLE
    pwsh -NoProfile -File .\experiments\Compare-MailMethod.ps1 -MailCount 20

    The same in PowerShell 7, with 20 mails per method.
#>
[CmdletBinding()]
param (
    [ValidateRange(1, 1000)]
    [int]$MailCount = 5
)

$ErrorActionPreference = 'Stop'

function Get-ExperimentEnvironment {
    [CmdletBinding()]
    param ()
    [ordered]@{
        RunUtc         = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
        PSVersion      = $PSVersionTable.PSVersion.ToString()
        PSEdition      = [string]$PSVersionTable.PSEdition
        OS             = [Environment]::OSVersion.VersionString
        Clr            = [Environment]::Version.ToString()
        Is64BitProcess = [Environment]::Is64BitProcess
    }
}

function Save-ExperimentResult {
    [CmdletBinding()]
    param ([string]$Name, $Data)
    $folder = Join-Path -Path $PSScriptRoot -ChildPath 'results'
    $null = New-Item -Path $folder -ItemType Directory -Force
    $stamp = [DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss')
    $file  = Join-Path -Path $folder -ChildPath ('{0}-{1}-{2}.json' -f $Name, $PSVersionTable.PSEdition, $stamp)
    $Data | ConvertTo-Json -Depth 8 | Set-Content -Path $file -Encoding UTF8
    $file
}

# The message of an [Obsolete] attribute on a type, or $null.
function Get-ObsoleteMessage {
    [CmdletBinding()]
    param ([Type]$Type)
    if ($null -eq $Type) { return $null }
    $attribute = @($Type.GetCustomAttributes([ObsoleteAttribute], $true)) | Select-Object -First 1
    if ($null -eq $attribute) { return $null }
    if ([string]::IsNullOrEmpty($attribute.Message)) { return '(obsolete, no message)' }
    $attribute.Message
}

# --- The test SMTP server -----------------------------------------------------------------
$serverScript = {
    param ($Folder, $State)
    $listener = New-Object -TypeName System.Net.Sockets.TcpListener -ArgumentList ([Net.IPAddress]::Loopback), 0
    $listener.Start()
    $State.Port  = $listener.LocalEndpoint.Port
    $State.Ready = $true
    try {
        while (-not $State.Stop) {
            if (-not $listener.Pending()) { Start-Sleep -Milliseconds 20; continue }
            $client = $listener.AcceptTcpClient()
            try {
                $stream = $client.GetStream()
                $reader = New-Object -TypeName System.IO.StreamReader -ArgumentList $stream, ([Text.Encoding]::ASCII)
                $writer = New-Object -TypeName System.IO.StreamWriter -ArgumentList $stream, ([Text.Encoding]::ASCII)
                $writer.NewLine = "`r`n"
                $writer.AutoFlush = $true
                $writer.WriteLine('220 localhost PSBar experiment SMTP')
                $data = $null
                $quit = $false
                while (-not $quit) {
                    $line = $reader.ReadLine()
                    if ($null -eq $line) { break }
                    if ($null -ne $data) {
                        if ($line -eq '.') {
                            $file = Join-Path -Path $Folder -ChildPath ([guid]::NewGuid().ToString('N') + '.txt')
                            [IO.File]::WriteAllText($file, $data.ToString())
                            $State.Received++
                            $writer.WriteLine('250 OK')
                            $data = $null
                        }
                        else {
                            if ($line.StartsWith('..')) { $line = $line.Substring(1) }
                            $null = $data.AppendLine($line)
                        }
                        continue
                    }
                    $verb = ($line -split ' ')[0].ToUpperInvariant()
                    if ($verb -eq 'DATA') {
                        $writer.WriteLine('354 End data with <CR><LF>.<CR><LF>')
                        $data = New-Object -TypeName System.Text.StringBuilder
                    }
                    elseif ($verb -eq 'QUIT') {
                        $writer.WriteLine('221 Bye')
                        $quit = $true
                    }
                    elseif (($verb -eq 'EHLO') -or ($verb -eq 'HELO')) {
                        $writer.WriteLine('250 localhost')
                    }
                    else {
                        $writer.WriteLine('250 OK')
                    }
                }
            }
            catch {
                $State.Errors.Add($_.Exception.Message)
            }
            finally {
                $client.Close()
            }
        }
    }
    finally {
        $listener.Stop()
    }
}

$workFolder   = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath ('psbar-exp-' + [guid]::NewGuid().ToString('N'))
$serverFolder = Join-Path -Path $workFolder -ChildPath 'server'
$pickupFolder = Join-Path -Path $workFolder -ChildPath 'pickup'
$null = New-Item -Path $serverFolder, $pickupFolder -ItemType Directory -Force

$state = [hashtable]::Synchronized(@{ Ready = $false; Stop = $false; Port = 0; Received = 0; Errors = (New-Object -TypeName System.Collections.ArrayList) })
$server = [PowerShell]::Create()
$null = $server.AddScript($serverScript).AddArgument($serverFolder).AddArgument($state)
$serverHandle = $server.BeginInvoke()
$waited = [Diagnostics.Stopwatch]::StartNew()
while (-not $state.Ready -and $waited.Elapsed.TotalSeconds -lt 10) { Start-Sleep -Milliseconds 50 }
if (-not $state.Ready) { throw 'The test SMTP server did not start.' }
$port = [int]$state.Port

$from = 'psbar-experiment@localhost'
$to   = 'test@localhost'
$results = New-Object -TypeName 'System.Collections.Generic.List[object]'
$sendMailCommand = Get-Command -Name Send-MailMessage -ErrorAction SilentlyContinue
$cmdletObsolete  = $null
if ($null -ne $sendMailCommand) { $cmdletObsolete = Get-ObsoleteMessage -Type $sendMailCommand.ImplementingType }
$smtpObsolete = Get-ObsoleteMessage -Type ([System.Net.Mail.SmtpClient])

# Runs one method: $Send sends one mail; $Count returns how many arrived so far.
function Invoke-MailMethod {
    [CmdletBinding()]
    param ([string]$Method, [string]$Delivery, [scriptblock]$Send, [scriptblock]$Count, $Obsolete)
    $row = [ordered]@{
        Method = $Method; Delivery = $Delivery; Supported = $true; Works = $false; Sent = 0; Arrived = 0
        DurationMs = $null; Warnings = @(); ObsoleteAttribute = $Obsolete; Error = $null
    }
    $before   = & $Count
    $warnings = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $clock    = [Diagnostics.Stopwatch]::StartNew()
    try {
        for ($i = 1; $i -le $MailCount; $i++) {
            # 3>&1: the warnings become output, so they can be recorded.
            $output = & $Send $i 3>&1
            foreach ($item in @($output)) {
                if ($item -is [System.Management.Automation.WarningRecord]) {
                    if (-not $warnings.Contains($item.Message)) { $warnings.Add($item.Message) }
                }
            }
            $row.Sent++
        }
    }
    catch {
        $row.Error = $_.Exception.Message
    }
    $clock.Stop()
    Start-Sleep -Milliseconds 300
    $row.DurationMs = [math]::Round($clock.Elapsed.TotalMilliseconds)
    $row.Arrived    = (& $Count) - $before
    $row.Works      = ($row.Arrived -eq $MailCount)
    $row.Warnings   = $warnings.ToArray()
    $row
}

$countServer = { [int]$state.Received }
$countPickup = { @(Get-ChildItem -Path $pickupFolder -Filter '*.eml').Count }

try {
    # Send-MailMessage / Smtp
    if ($null -ne $sendMailCommand) {
        $results.Add((Invoke-MailMethod -Method 'Send-MailMessage' -Delivery 'Smtp' -Obsolete $cmdletObsolete -Count $countServer -Send {
            param ($n)
            Send-MailMessage -SmtpServer '127.0.0.1' -Port $port -From $from -To $to -Subject "Send-MailMessage $n" -Body 'Experiment' -ErrorAction Stop
        }))
    }
    else {
        $results.Add([ordered]@{ Method = 'Send-MailMessage'; Delivery = 'Smtp'; Supported = $false; Works = $false; Error = 'Send-MailMessage does not exist in this PowerShell.' })
    }

    # Send-MailMessage / PickupDirectory: does the cmdlet offer a parameter for it?
    $pickupParameters = @()
    if ($null -ne $sendMailCommand) {
        $pickupParameters = @($sendMailCommand.Parameters.Keys | Where-Object { ($_ -like '*Pickup*') -or ($_ -like '*DeliveryMethod*') })
    }
    $results.Add([ordered]@{
        Method = 'Send-MailMessage'; Delivery = 'PickupDirectory'; Supported = ($pickupParameters.Count -gt 0); Works = $false
        Sent = 0; Arrived = 0; DurationMs = $null; Warnings = @(); ObsoleteAttribute = $cmdletObsolete
        Error = $(if ($pickupParameters.Count -eq 0) { 'Send-MailMessage has no parameter for a pickup directory: it always needs an SMTP server.' } else { $null })
    })

    # SmtpClient / Smtp
    $results.Add((Invoke-MailMethod -Method 'System.Net.Mail.SmtpClient' -Delivery 'Smtp' -Obsolete $smtpObsolete -Count $countServer -Send {
        param ($n)
        $client  = New-Object -TypeName System.Net.Mail.SmtpClient -ArgumentList '127.0.0.1', $port
        $message = New-Object -TypeName System.Net.Mail.MailMessage -ArgumentList $from, $to, "SmtpClient $n", 'Experiment'
        try { $client.Send($message) } finally { $message.Dispose(); $client.Dispose() }
    }))

    # SmtpClient / PickupDirectory
    $results.Add((Invoke-MailMethod -Method 'System.Net.Mail.SmtpClient' -Delivery 'PickupDirectory' -Obsolete $smtpObsolete -Count $countPickup -Send {
        param ($n)
        $client = New-Object -TypeName System.Net.Mail.SmtpClient
        $client.DeliveryMethod = [System.Net.Mail.SmtpDeliveryMethod]::SpecifiedPickupDirectory
        $client.PickupDirectoryLocation = $pickupFolder
        $message = New-Object -TypeName System.Net.Mail.MailMessage -ArgumentList $from, $to, "Pickup $n", 'Experiment'
        try { $client.Send($message) } finally { $message.Dispose(); $client.Dispose() }
    }))
}
finally {
    $state.Stop = $true
    try { $null = $server.EndInvoke($serverHandle) } catch { Write-Verbose "Test server: $($_.Exception.Message)" }
    $server.Dispose()
}

$data = [ordered]@{
    Experiment   = 'Compare-MailMethod'
    Environment  = Get-ExperimentEnvironment
    Parameters   = [ordered]@{ MailCount = $MailCount }
    ServerErrors = @($state.Errors)
    Results      = $results.ToArray()
}
$file = Save-ExperimentResult -Name 'Compare-MailMethod' -Data $data
Remove-Item -Path $workFolder -Recurse -Force -ErrorAction SilentlyContinue

$results | ForEach-Object { [PSCustomObject]$_ } | Format-Table Method, Delivery, Supported, Works, Arrived, DurationMs, @{ Name = 'Warnings'; Expression = { @($_.Warnings).Count } } -AutoSize
"Results: $file"
