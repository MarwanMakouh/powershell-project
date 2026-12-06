# Bronnen

Alle bronnen die in het project gebruikt zijn, in APA 7. Geraadpleegd op
6 december 2026, tenzij anders vermeld.

Afspraken voor deze lijst:

- **z.d.** (zonder datum): de pagina toont geen vaste publicatiedatum, of de
  datum moet nog opgezocht worden. Microsoft Learn toont bovenaan een datum
  van de laatste wijziging; vul die in als je hem wil gebruiken.
- Bij meerdere bronnen van dezelfde auteur zonder datum volgt een letter
  (z.d.-a, z.d.-b, ...), op alfabetische volgorde van de titel. In de tekst
  verwijs je zo: (Microsoft, z.d.-l). Werken zonder datum staan voor de
  gedateerde werken van dezelfde auteur, zoals APA 7 voorschrijft.
- **⚠ controleren**: de bron bestaat, maar het exacte pad van de URL kan
  verschoven zijn (Microsoft verplaatst oudere pagina's naar
  `previous-versions`). Open de link en pas hem aan als hij doorverwijst of
  niet werkt.

## Onderwerpen en hun bronnen

| Onderwerp | Waar in het project | Bronnen |
|---|---|---|
| PowerShell Remoting | `Install-PSBar`, `Sync-PSBarData`, `Test-PSBarEndpoint` | Microsoft (z.d.-b, z.d.-c, z.d.-g, z.d.-l) |
| PowerShell Direct | labscripts vanaf de Hyper-V-host | Microsoft (z.d.-q) |
| Kerberos en het double-hop-probleem | rechtenmodel, probleemoplossing 3 en 4 | Microsoft (z.d.-m, z.d.-n, z.d.-p, z.d.-r) |
| Task Scheduler en S4U | `Register-PSBarTask` | Microsoft (z.d.-o, z.d.-t, z.d.-z, z.d.-ab, z.d.-ac) |
| DPAPI en Export-Clixml | `Save-PSBarCredential` | Microsoft (z.d.-i, z.d.-v) |
| SQLite: back-up en `VACUUM INTO` | `Backup-PSBarDatabase`, `Invoke-PSBarMaintenance` | SQLite (2019, z.d.-d, z.d.-h, z.d.-i) |
| SQLite: gelijktijdige toegang | `Invoke-PSBarTransaction`, synchronisatie | SQLite (z.d.-c) |
| SQLite: partiële indexen | `001_initial.sql` | SQLite (z.d.-f) |
| SQLite: upsert en `INSERT OR IGNORE` | `Invoke-PSBarUpsert`, `Merge-PSBarPendingData` | SQLite (z.d.-e, z.d.-g) |
| SQLite: schema wijzigen | `004_synclog_status.sql` | SQLite (z.d.-a) |
| PSSQLite en System.Data.SQLite | `PSBar/vendor` | Frame (z.d.); System.Data.SQLite (z.d.) |
| Microsoft.Data.Sqlite | `experiments/Compare-SqliteProvider.ps1` | Microsoft (z.d.-s) |
| ImportExcel | `Export-PSBarOrderProposal` | Finke (z.d.) |
| Mail | `Send-PSBarMail`, `experiments/Compare-MailMethod.ps1` | Microsoft (z.d.-ad, z.d.-ae) |
| Pester | `Tests/` | Pester (z.d.-a, z.d.-b, z.d.-c) |
| PSScriptAnalyzer | CI, `PSScriptAnalyzerSettings.psd1` | Microsoft (z.d.-w, z.d.-x) |
| Active Directory-cmdlets | `lab/Install-PSBarLabDomain.ps1`, `lab/Initialize-PSBarLabDirectory.ps1` | Microsoft (z.d.-d, z.d.-k, z.d.-ag) |
| gMSA | rechtenmodel, als mogelijke verbetering | Microsoft (z.d.-j) |
| DNS-registratie | `lab/Invoke-PSBarLabSetup.ps1` | Microsoft (z.d.-y) |
| Hyper-V-checkpoints | `lab/Reset-PSBarLab.ps1` | Microsoft (z.d.-aa) |
| Conventies voor cmdlets | naamgeving, help, `-WhatIf` | Microsoft (z.d.-a, z.d.-e, z.d.-h) |
| Tijd in ISO 8601 | alle tijdstippen | Microsoft (z.d.-af) |
| Continue integratie | `.github/workflows/pester.yml` | GitHub (z.d.) |
| Opslagformaat: SQLite tegenover een server | `design.md`, keuze 1 | SQLite (z.d.-b); Oracle (z.d.) |
| Remoting over SSH | `design.md`, keuze 5 | Microsoft (z.d.-u) |
| MailKit | `design.md`, keuze 8 | Stedfast (z.d.) |
| Office via COM op een server | `design.md`, keuze 9 | Microsoft (z.d.-f) |
| Dashboard | `design.md`, keuze 10 | Microsoft (z.d.-ah, z.d.-ai); Ironman Software (z.d.) |

## Literatuurlijst

Finke, D. (z.d.). *ImportExcel* [Broncode]. GitHub.
https://github.com/dfinke/ImportExcel

Frame, W. (z.d.). *PSSQLite* [Broncode]. GitHub.
https://github.com/RamblingCookieMonster/PSSQLite

GitHub. (z.d.). *GitHub Actions documentation*. GitHub Docs.
https://docs.github.com/en/actions

Ironman Software. (z.d.). *PowerShell Universal documentation*.
https://docs.powershelluniversal.com/

Microsoft. (z.d.-a). *about_Comment_Based_Help*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.core/about/about_comment_based_help

Microsoft. (z.d.-b). *about_Remote*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.core/about/about_remote

Microsoft. (z.d.-c). *about_Remote_Requirements*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.core/about/about_remote_requirements

Microsoft. (z.d.-d). *ActiveDirectory*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/module/activedirectory/

Microsoft. (z.d.-e). *Approved verbs for PowerShell commands*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/scripting/developer/cmdlet/approved-verbs-for-windows-powershell-commands

Microsoft. (z.d.-f). *Considerations for server-side Automation of Office*. Microsoft Support. ⚠ controleren
https://support.microsoft.com/en-us/topic/considerations-for-server-side-automation-of-office-48bcfe93-8a89-47f1-0bce-017433ad79e2

Microsoft. (z.d.-g). *Copy-Item*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.management/copy-item

Microsoft. (z.d.-h). *Everything you wanted to know about ShouldProcess*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/scripting/learn/deep-dives/everything-about-shouldprocess

Microsoft. (z.d.-i). *Export-Clixml*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.utility/export-clixml

Microsoft. (z.d.-j). *Group Managed Service Accounts overview*. Microsoft Learn.
https://learn.microsoft.com/en-us/windows-server/security/group-managed-service-accounts/group-managed-service-accounts-overview

Microsoft. (z.d.-k). *Install-ADDSForest*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/module/addsdeployment/install-addsforest

Microsoft. (z.d.-l). *Invoke-Command*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.core/invoke-command

Microsoft. (z.d.-m). *Kerberos authentication overview*. Microsoft Learn.
https://learn.microsoft.com/en-us/windows-server/security/kerberos/kerberos-authentication-overview

Microsoft. (z.d.-n). *klist*. Microsoft Learn.
https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/klist

Microsoft. (z.d.-o). *Log on as a batch job*. Microsoft Learn. ⚠ controleren
https://learn.microsoft.com/en-us/previous-versions/windows/it-pro/windows-10/security/threat-protection/security-policy-settings/log-on-as-a-batch-job

Microsoft. (z.d.-p). *Making the second hop in PowerShell Remoting*. Microsoft Learn. ⚠ controleren
https://learn.microsoft.com/en-us/powershell/scripting/security/remoting/ps-remoting-second-hop

Microsoft. (z.d.-q). *Manage Windows virtual machines with PowerShell Direct*. Microsoft Learn.
https://learn.microsoft.com/en-us/virtualization/hyper-v-on-windows/user-guide/powershell-direct

Microsoft. (z.d.-r). *Maximum tolerance for computer clock synchronization*. Microsoft Learn. ⚠ controleren
https://learn.microsoft.com/en-us/previous-versions/windows/it-pro/windows-10/security/threat-protection/security-policy-settings/maximum-tolerance-for-computer-clock-synchronization

Microsoft. (z.d.-s). *Microsoft.Data.Sqlite overview*. Microsoft Learn.
https://learn.microsoft.com/en-us/dotnet/standard/data/sqlite/

Microsoft. (z.d.-t). *New-ScheduledTaskPrincipal*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/module/scheduledtasks/new-scheduledtaskprincipal

Microsoft. (z.d.-u). *PowerShell remoting over SSH*. Microsoft Learn. ⚠ controleren
https://learn.microsoft.com/en-us/powershell/scripting/security/remoting/ssh-remoting-in-powershell

Microsoft. (z.d.-v). *ProtectedData class*. Microsoft Learn.
https://learn.microsoft.com/en-us/dotnet/api/system.security.cryptography.protecteddata

Microsoft. (z.d.-w). *PSScriptAnalyzer module overview*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/utility-modules/psscriptanalyzer/overview

Microsoft. (z.d.-x). *PSScriptAnalyzer rules and recommendations*. Microsoft Learn. ⚠ controleren
https://learn.microsoft.com/en-us/powershell/utility-modules/psscriptanalyzer/rules/readme

Microsoft. (z.d.-y). *Register-DnsClient*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/module/dnsclient/register-dnsclient

Microsoft. (z.d.-z). *Register-ScheduledTask*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/module/scheduledtasks/register-scheduledtask

Microsoft. (z.d.-aa). *Restore-VMSnapshot*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/module/hyper-v/restore-vmsnapshot

Microsoft. (z.d.-ab). *secedit*. Microsoft Learn.
https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/secedit

Microsoft. (z.d.-ac). *Security contexts for tasks*. Microsoft Learn. ⚠ controleren
https://learn.microsoft.com/en-us/windows/win32/taskschd/security-contexts-for-running-tasks

Microsoft. (z.d.-ad). *Send-MailMessage*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.utility/send-mailmessage

Microsoft. (z.d.-ae). *SmtpClient class*. Microsoft Learn.
https://learn.microsoft.com/en-us/dotnet/api/system.net.mail.smtpclient

Microsoft. (z.d.-af). *Standard date and time format strings*. Microsoft Learn.
https://learn.microsoft.com/en-us/dotnet/standard/base-types/standard-date-and-time-format-strings

Microsoft. (z.d.-ag). *Test-ADDSForestInstallation*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/module/addsdeployment/test-addsforestinstallation

Microsoft. (z.d.-ah). *Windows Forms documentation*. Microsoft Learn.
https://learn.microsoft.com/en-us/dotnet/desktop/winforms/

Microsoft. (z.d.-ai). *Windows Presentation Foundation documentation*. Microsoft Learn.
https://learn.microsoft.com/en-us/dotnet/desktop/wpf/

Oracle. (z.d.). *MySQL Connector/NET developer guide*. MySQL.
https://dev.mysql.com/doc/connector-net/en/

Pester. (z.d.-a). *Code coverage*. Pester.
https://pester.dev/docs/usage/code-coverage

Pester. (z.d.-b). *Mocking*. Pester.
https://pester.dev/docs/usage/mocking

Pester. (z.d.-c). *Quick start*. Pester.
https://pester.dev/docs/quick-start

SQLite. (z.d.-a). *ALTER TABLE*. https://www.sqlite.org/lang_altertable.html

SQLite. (z.d.-b). *Appropriate uses for SQLite*. https://www.sqlite.org/whentouse.html

SQLite. (z.d.-c). *File locking and concurrency in SQLite version 3*.
https://www.sqlite.org/lockingv3.html

SQLite. (z.d.-d). *How to corrupt an SQLite database file*.
https://www.sqlite.org/howtocorrupt.html

SQLite. (z.d.-e). *The ON CONFLICT clause*. https://www.sqlite.org/lang_conflict.html

SQLite. (z.d.-f). *Partial indexes*. https://www.sqlite.org/partialindex.html

SQLite. (z.d.-g). *UPSERT*. https://www.sqlite.org/lang_upsert.html

SQLite. (z.d.-h). *Using the SQLite online backup API*. https://www.sqlite.org/backup.html

SQLite. (z.d.-i). *VACUUM*. https://www.sqlite.org/lang_vacuum.html

SQLite. (2019, 7 februari). *SQLite release 3.27.0 on 2019-02-07*.
https://www.sqlite.org/releaselog/3_27_0.html

Stedfast, J. (z.d.). *MailKit* [Broncode]. GitHub.
https://github.com/jstedfast/MailKit

System.Data.SQLite. (z.d.). *System.Data.SQLite*. https://system.data.sqlite.org/
