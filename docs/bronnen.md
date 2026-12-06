# Bronnen

Alle bronnen die in het project gebruikt zijn, in APA 7. Geraadpleegd op
6 december 2026, tenzij anders vermeld.

Afspraken voor deze lijst:

- **z.d.** (zonder datum): de pagina toont geen vaste publicatiedatum, of de
  datum moet nog opgezocht worden. Microsoft Learn toont bovenaan een datum
  van de laatste wijziging; vul die in als je hem wil gebruiken.
- Bij meerdere bronnen van dezelfde auteur zonder datum volgt een letter
  (z.d.-a, z.d.-b, ...), op alfabetische volgorde van de titel. In de tekst
  verwijs je zo: (Microsoft, z.d.-k).
- **⚠ controleren**: de bron bestaat, maar het exacte pad van de URL kan
  verschoven zijn (Microsoft verplaatst oudere pagina's naar
  `previous-versions`). Open de link en pas hem aan als hij doorverwijst of
  niet werkt.

## Onderwerpen en hun bronnen

| Onderwerp | Waar in het project | Bronnen |
|---|---|---|
| PowerShell Remoting | `Install-PSBar`, `Sync-PSBarData`, `Test-PSBarEndpoint` | Microsoft (z.d.-b, z.d.-c, z.d.-f, z.d.-k) |
| PowerShell Direct | labscripts vanaf de Hyper-V-host | Microsoft (z.d.-p) |
| Kerberos en het double-hop-probleem | rechtenmodel, probleemoplossing 3 en 4 | Microsoft (z.d.-l, z.d.-m, z.d.-o, z.d.-q) |
| Task Scheduler en S4U | `Register-PSBarTask` | Microsoft (z.d.-n, z.d.-s, z.d.-x, z.d.-z, z.d.-aa) |
| DPAPI en Export-Clixml | `Save-PSBarCredential` | Microsoft (z.d.-h, z.d.-t) |
| SQLite: `VACUUM INTO` en back-up | `Backup-PSBarDatabase`, `Invoke-PSBarMaintenance` | SQLite (2019, z.d.-c, z.d.-g, z.d.-h) |
| SQLite: gelijktijdige toegang | `Invoke-PSBarTransaction`, synchronisatie | SQLite (z.d.-b) |
| SQLite: partiële indexen | `001_initial.sql` | SQLite (z.d.-e) |
| SQLite: upsert en `INSERT OR IGNORE` | `Invoke-PSBarUpsert`, `Merge-PSBarPendingData` | SQLite (z.d.-d, z.d.-f) |
| SQLite: schema wijzigen | `004_synclog_status.sql` | SQLite (z.d.-a) |
| PSSQLite en System.Data.SQLite | `PSBar/vendor` | Frame (z.d.); System.Data.SQLite (z.d.) |
| Microsoft.Data.Sqlite | `experiments/Compare-SqliteProvider.ps1` | Microsoft (z.d.-r) |
| ImportExcel | `Export-PSBarOrderProposal` | Finke (z.d.) |
| Mail | `Send-PSBarMail`, `experiments/Compare-MailMethod.ps1` | Microsoft (z.d.-ab, z.d.-ac) |
| Pester | `Tests/` | Pester (z.d.-a, z.d.-b, z.d.-c) |
| PSScriptAnalyzer | CI, `PSScriptAnalyzerSettings.psd1` | Microsoft (z.d.-u, z.d.-v) |
| Active Directory-cmdlets | `lab/Install-PSBarLabDomain.ps1`, `lab/Initialize-PSBarLabDirectory.ps1` | Microsoft (z.d.-d, z.d.-j, z.d.-ae) |
| gMSA | rechtenmodel, als mogelijke verbetering | Microsoft (z.d.-i) |
| DNS-registratie | `lab/Invoke-PSBarLabSetup.ps1` | Microsoft (z.d.-w) |
| Hyper-V-checkpoints | `lab/Reset-PSBarLab.ps1` | Microsoft (z.d.-y) |
| Conventies voor cmdlets | naamgeving, help, `-WhatIf` | Microsoft (z.d.-a, z.d.-e, z.d.-g) |
| Tijd in ISO 8601 | alle tijdstippen | Microsoft (z.d.-ad) |
| Continue integratie | `.github/workflows/pester.yml` | GitHub (z.d.) |

## Literatuurlijst

Finke, D. (z.d.). *ImportExcel* [Broncode]. GitHub.
https://github.com/dfinke/ImportExcel

Frame, W. (z.d.). *PSSQLite* [Broncode]. GitHub.
https://github.com/RamblingCookieMonster/PSSQLite

GitHub. (z.d.). *GitHub Actions documentation*. GitHub Docs.
https://docs.github.com/en/actions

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

Microsoft. (z.d.-f). *Copy-Item*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.management/copy-item

Microsoft. (z.d.-g). *Everything you wanted to know about ShouldProcess*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/scripting/learn/deep-dives/everything-about-shouldprocess

Microsoft. (z.d.-h). *Export-Clixml*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.utility/export-clixml

Microsoft. (z.d.-i). *Group Managed Service Accounts overview*. Microsoft Learn.
https://learn.microsoft.com/en-us/windows-server/security/group-managed-service-accounts/group-managed-service-accounts-overview

Microsoft. (z.d.-j). *Install-ADDSForest*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/module/addsdeployment/install-addsforest

Microsoft. (z.d.-k). *Invoke-Command*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.core/invoke-command

Microsoft. (z.d.-l). *Kerberos authentication overview*. Microsoft Learn.
https://learn.microsoft.com/en-us/windows-server/security/kerberos/kerberos-authentication-overview

Microsoft. (z.d.-m). *klist*. Microsoft Learn.
https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/klist

Microsoft. (z.d.-n). *Log on as a batch job*. Microsoft Learn. ⚠ controleren
https://learn.microsoft.com/en-us/previous-versions/windows/it-pro/windows-10/security/threat-protection/security-policy-settings/log-on-as-a-batch-job

Microsoft. (z.d.-o). *Making the second hop in PowerShell Remoting*. Microsoft Learn. ⚠ controleren
https://learn.microsoft.com/en-us/powershell/scripting/security/remoting/ps-remoting-second-hop

Microsoft. (z.d.-p). *Manage Windows virtual machines with PowerShell Direct*. Microsoft Learn.
https://learn.microsoft.com/en-us/virtualization/hyper-v-on-windows/user-guide/powershell-direct

Microsoft. (z.d.-q). *Maximum tolerance for computer clock synchronization*. Microsoft Learn. ⚠ controleren
https://learn.microsoft.com/en-us/previous-versions/windows/it-pro/windows-10/security/threat-protection/security-policy-settings/maximum-tolerance-for-computer-clock-synchronization

Microsoft. (z.d.-r). *Microsoft.Data.Sqlite overview*. Microsoft Learn.
https://learn.microsoft.com/en-us/dotnet/standard/data/sqlite/

Microsoft. (z.d.-s). *New-ScheduledTaskPrincipal*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/module/scheduledtasks/new-scheduledtaskprincipal

Microsoft. (z.d.-t). *ProtectedData class*. Microsoft Learn.
https://learn.microsoft.com/en-us/dotnet/api/system.security.cryptography.protecteddata

Microsoft. (z.d.-u). *PSScriptAnalyzer module overview*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/utility-modules/psscriptanalyzer/overview

Microsoft. (z.d.-v). *PSScriptAnalyzer rules and recommendations*. Microsoft Learn. ⚠ controleren
https://learn.microsoft.com/en-us/powershell/utility-modules/psscriptanalyzer/rules/readme

Microsoft. (z.d.-w). *Register-DnsClient*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/module/dnsclient/register-dnsclient

Microsoft. (z.d.-x). *Register-ScheduledTask*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/module/scheduledtasks/register-scheduledtask

Microsoft. (z.d.-y). *Restore-VMSnapshot*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/module/hyper-v/restore-vmsnapshot

Microsoft. (z.d.-z). *secedit*. Microsoft Learn.
https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/secedit

Microsoft. (z.d.-aa). *Security contexts for tasks*. Microsoft Learn. ⚠ controleren
https://learn.microsoft.com/en-us/windows/win32/taskschd/security-contexts-for-running-tasks

Microsoft. (z.d.-ab). *Send-MailMessage*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.utility/send-mailmessage

Microsoft. (z.d.-ac). *SmtpClient class*. Microsoft Learn.
https://learn.microsoft.com/en-us/dotnet/api/system.net.mail.smtpclient

Microsoft. (z.d.-ad). *Standard date and time format strings*. Microsoft Learn.
https://learn.microsoft.com/en-us/dotnet/standard/base-types/standard-date-and-time-format-strings

Microsoft. (z.d.-ae). *Test-ADDSForestInstallation*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/module/addsdeployment/test-addsforestinstallation

Pester. (z.d.-a). *Code coverage*. Pester.
https://pester.dev/docs/usage/code-coverage

Pester. (z.d.-b). *Mocking*. Pester.
https://pester.dev/docs/usage/mocking

Pester. (z.d.-c). *Quick start*. Pester.
https://pester.dev/docs/quick-start

SQLite. (2019, 7 februari). *SQLite release 3.27.0 on 2019-02-07*.
https://www.sqlite.org/releaselog/3_27_0.html

SQLite. (z.d.-a). *ALTER TABLE*. https://www.sqlite.org/lang_altertable.html

SQLite. (z.d.-b). *File locking and concurrency in SQLite version 3*.
https://www.sqlite.org/lockingv3.html

SQLite. (z.d.-c). *How to corrupt an SQLite database file*.
https://www.sqlite.org/howtocorrupt.html

SQLite. (z.d.-d). *The ON CONFLICT clause*. https://www.sqlite.org/lang_conflict.html

SQLite. (z.d.-e). *Partial indexes*. https://www.sqlite.org/partialindex.html

SQLite. (z.d.-f). *UPSERT*. https://www.sqlite.org/lang_upsert.html

SQLite. (z.d.-g). *Using the SQLite online backup API*. https://www.sqlite.org/backup.html

SQLite. (z.d.-h). *VACUUM*. https://www.sqlite.org/lang_vacuum.html

System.Data.SQLite. (z.d.). *System.Data.SQLite*. https://system.data.sqlite.org/
