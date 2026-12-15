# Bronnen

Alle bronnen die in het project gebruikt zijn, in APA 7. Geraadpleegd op
6 december 2026, tenzij anders vermeld. De bronnen van versie 1.2.0
(desired state en de AD-groep) kwamen erbij op 11 december 2026.

Afspraken voor deze lijst:

- **z.d.** (zonder datum): de pagina toont geen vaste publicatiedatum, of de
  datum moet nog opgezocht worden. Microsoft Learn toont bovenaan een datum
  van de laatste wijziging; vul die in als je hem wil gebruiken.
- Bij meerdere bronnen van dezelfde auteur zonder datum volgt een letter
  (z.d.-a, z.d.-b, ...), op alfabetische volgorde van de titel. In de tekst
  verwijs je zo: (Microsoft, z.d.-o). Werken zonder datum staan voor de
  gedateerde werken van dezelfde auteur, zoals APA 7 voorschrijft.
- **⚠ controleren**: de bron bestaat, maar het exacte pad van de URL kan
  verschoven zijn (Microsoft verplaatst oudere pagina's naar
  `previous-versions`). Open de link en pas hem aan als hij doorverwijst of
  niet werkt.

## Onderwerpen en hun bronnen

| Onderwerp | Waar in het project | Bronnen |
|---|---|---|
| PowerShell Remoting | `Install-PSBar`, `Sync-PSBarData`, `Test-PSBarEndpoint` | Microsoft (z.d.-b, z.d.-c, z.d.-g, z.d.-o) |
| PowerShell Direct | labscripts vanaf de Hyper-V-host | Microsoft (z.d.-t) |
| Kerberos en het double-hop-probleem | rechtenmodel, probleemoplossing 3 en 4 | Microsoft (z.d.-p, z.d.-q, z.d.-s, z.d.-u) |
| Task Scheduler en S4U | `Register-PSBarTask` | Microsoft (z.d.-r, z.d.-w, z.d.-ad, z.d.-ag, z.d.-ah) |
| DPAPI en Export-Clixml | `Save-PSBarCredential` | Microsoft (z.d.-j, z.d.-z) |
| SQLite: back-up en `VACUUM INTO` | `Backup-PSBarDatabase`, `Invoke-PSBarMaintenance` | SQLite (2019, z.d.-d, z.d.-h, z.d.-i) |
| SQLite: gelijktijdige toegang | `Invoke-PSBarTransaction`, synchronisatie | SQLite (z.d.-c) |
| SQLite: partiële indexen | `001_initial.sql` | SQLite (z.d.-f) |
| SQLite: upsert en `INSERT OR IGNORE` | `Invoke-PSBarUpsert`, `Merge-PSBarPendingData` | SQLite (z.d.-e, z.d.-g) |
| SQLite: schema wijzigen | `004_synclog_status.sql` | SQLite (z.d.-a) |
| PSSQLite en System.Data.SQLite | `PSBar/vendor` | Frame (z.d.); System.Data.SQLite (z.d.) |
| Microsoft.Data.Sqlite | `experiments/Compare-SqliteProvider.ps1` | Microsoft (z.d.-v) |
| ImportExcel | `Export-PSBarOrderProposal` | Finke (z.d.) |
| Mail | `Send-PSBarMail`, `experiments/Compare-MailMethod.ps1` | Microsoft (z.d.-ai, z.d.-aj) |
| Pester | `Tests/` | Pester (z.d.-a, z.d.-b, z.d.-c) |
| PSScriptAnalyzer | CI, `PSScriptAnalyzerSettings.psd1` | Microsoft (z.d.-aa, z.d.-ab) |
| Active Directory-cmdlets | `lab/Install-PSBarLabDomain.ps1`, `lab/Initialize-PSBarLabDirectory.ps1` | Microsoft (z.d.-d, z.d.-n, z.d.-al) |
| gMSA | account van de nachtelijke run (versie 1.3.0) | Microsoft (z.d.-l) |
| DNS-registratie | `lab/Invoke-PSBarLabSetup.ps1` | Microsoft (z.d.-ac) |
| Hyper-V-checkpoints | `lab/Reset-PSBarLab.ps1` | Microsoft (z.d.-ae) |
| Conventies voor cmdlets | naamgeving, help, `-WhatIf` | Microsoft (z.d.-a, z.d.-e, z.d.-i) |
| Tijd in ISO 8601 | alle tijdstippen | Microsoft (z.d.-ak) |
| Continue integratie | `.github/workflows/pester.yml` | GitHub (z.d.) |
| Opslagformaat: SQLite tegenover een server | `design.md`, keuze 1 | SQLite (z.d.-b); Oracle (z.d.) |
| Remoting over SSH | `design.md`, keuze 5 | Microsoft (z.d.-y) |
| MailKit | `design.md`, keuze 8 | Stedfast (z.d.) |
| Office via COM op een server | `design.md`, keuze 9 | Microsoft (z.d.-f) |
| Dashboard | `design.md`, keuzes 10, 18 en 19 | Microsoft (z.d.-am, z.d.-an); Ironman Software (z.d.) |
| Contrast en leesbaarheid | `design.md`, keuze 19; `Tests/Unit/DashboardTheme.Tests.ps1` | World Wide Web Consortium (2018) |
| Gewenste toestand en drift: DSC en Group Policy | `Get-PSBarDrift`, `Repair-PSBarEndpoint`, `design.md`, keuze 15 | Microsoft (z.d.-m, z.d.-x) |
| Verbruikspunten uit een AD-groep | `Get-PSBarEndpointList`, `Find-PSBarDirectoryEntry`, `design.md`, keuze 16 | Microsoft (z.d.-h, z.d.-k, z.d.-af); Smith (2006) |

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

Microsoft. (z.d.-h). *DirectorySearcher class*. Microsoft Learn.
https://learn.microsoft.com/en-us/dotnet/api/system.directoryservices.directorysearcher

Microsoft. (z.d.-i). *Everything you wanted to know about ShouldProcess*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/scripting/learn/deep-dives/everything-about-shouldprocess

Microsoft. (z.d.-j). *Export-Clixml*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.utility/export-clixml

Microsoft. (z.d.-k). *Get-ADGroupMember*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/module/activedirectory/get-adgroupmember

Microsoft. (z.d.-l). *Group Managed Service Accounts overview*. Microsoft Learn.
https://learn.microsoft.com/en-us/windows-server/security/group-managed-service-accounts/group-managed-service-accounts-overview

Microsoft. (z.d.-m). *Group Policy overview*. Microsoft Learn. ⚠ controleren
https://learn.microsoft.com/en-us/windows-server/identity/ad-ds/manage/group-policy/group-policy-overview

Microsoft. (z.d.-n). *Install-ADDSForest*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/module/addsdeployment/install-addsforest

Microsoft. (z.d.-o). *Invoke-Command*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.core/invoke-command

Microsoft. (z.d.-p). *Kerberos authentication overview*. Microsoft Learn.
https://learn.microsoft.com/en-us/windows-server/security/kerberos/kerberos-authentication-overview

Microsoft. (z.d.-q). *klist*. Microsoft Learn.
https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/klist

Microsoft. (z.d.-r). *Log on as a batch job*. Microsoft Learn. ⚠ controleren
https://learn.microsoft.com/en-us/previous-versions/windows/it-pro/windows-10/security/threat-protection/security-policy-settings/log-on-as-a-batch-job

Microsoft. (z.d.-s). *Making the second hop in PowerShell Remoting*. Microsoft Learn. ⚠ controleren
https://learn.microsoft.com/en-us/powershell/scripting/security/remoting/ps-remoting-second-hop

Microsoft. (z.d.-t). *Manage Windows virtual machines with PowerShell Direct*. Microsoft Learn.
https://learn.microsoft.com/en-us/virtualization/hyper-v-on-windows/user-guide/powershell-direct

Microsoft. (z.d.-u). *Maximum tolerance for computer clock synchronization*. Microsoft Learn. ⚠ controleren
https://learn.microsoft.com/en-us/previous-versions/windows/it-pro/windows-10/security/threat-protection/security-policy-settings/maximum-tolerance-for-computer-clock-synchronization

Microsoft. (z.d.-v). *Microsoft.Data.Sqlite overview*. Microsoft Learn.
https://learn.microsoft.com/en-us/dotnet/standard/data/sqlite/

Microsoft. (z.d.-w). *New-ScheduledTaskPrincipal*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/module/scheduledtasks/new-scheduledtaskprincipal

Microsoft. (z.d.-x). *PowerShell Desired State Configuration overview*. Microsoft Learn. ⚠ controleren
https://learn.microsoft.com/en-us/powershell/dsc/overview

Microsoft. (z.d.-y). *PowerShell remoting over SSH*. Microsoft Learn. ⚠ controleren
https://learn.microsoft.com/en-us/powershell/scripting/security/remoting/ssh-remoting-in-powershell

Microsoft. (z.d.-z). *ProtectedData class*. Microsoft Learn.
https://learn.microsoft.com/en-us/dotnet/api/system.security.cryptography.protecteddata

Microsoft. (z.d.-aa). *PSScriptAnalyzer module overview*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/utility-modules/psscriptanalyzer/overview

Microsoft. (z.d.-ab). *PSScriptAnalyzer rules and recommendations*. Microsoft Learn. ⚠ controleren
https://learn.microsoft.com/en-us/powershell/utility-modules/psscriptanalyzer/rules/readme

Microsoft. (z.d.-ac). *Register-DnsClient*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/module/dnsclient/register-dnsclient

Microsoft. (z.d.-ad). *Register-ScheduledTask*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/module/scheduledtasks/register-scheduledtask

Microsoft. (z.d.-ae). *Restore-VMSnapshot*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/module/hyper-v/restore-vmsnapshot

Microsoft. (z.d.-af). *Search filter syntax*. Microsoft Learn.
https://learn.microsoft.com/en-us/windows/win32/adsi/search-filter-syntax

Microsoft. (z.d.-ag). *secedit*. Microsoft Learn.
https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/secedit

Microsoft. (z.d.-ah). *Security contexts for tasks*. Microsoft Learn. ⚠ controleren
https://learn.microsoft.com/en-us/windows/win32/taskschd/security-contexts-for-running-tasks

Microsoft. (z.d.-ai). *Send-MailMessage*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.utility/send-mailmessage

Microsoft. (z.d.-aj). *SmtpClient class*. Microsoft Learn.
https://learn.microsoft.com/en-us/dotnet/api/system.net.mail.smtpclient

Microsoft. (z.d.-ak). *Standard date and time format strings*. Microsoft Learn.
https://learn.microsoft.com/en-us/dotnet/standard/base-types/standard-date-and-time-format-strings

Microsoft. (z.d.-al). *Test-ADDSForestInstallation*. Microsoft Learn.
https://learn.microsoft.com/en-us/powershell/module/addsdeployment/test-addsforestinstallation

Microsoft. (z.d.-am). *Windows Forms documentation*. Microsoft Learn.
https://learn.microsoft.com/en-us/dotnet/desktop/winforms/

Microsoft. (z.d.-an). *Windows Presentation Foundation documentation*. Microsoft Learn.
https://learn.microsoft.com/en-us/dotnet/desktop/wpf/

Oracle. (z.d.). *MySQL Connector/NET developer guide*. MySQL.
https://dev.mysql.com/doc/connector-net/en/

Pester. (z.d.-a). *Code coverage*. Pester.
https://pester.dev/docs/usage/code-coverage

Pester. (z.d.-b). *Mocking*. Pester.
https://pester.dev/docs/usage/mocking

Pester. (z.d.-c). *Quick start*. Pester.
https://pester.dev/docs/quick-start

Smith, M. (Ed.). (2006). *Lightweight Directory Access Protocol (LDAP): String representation of search filters* (RFC 4515). Internet Engineering Task Force.
https://doi.org/10.17487/RFC4515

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

World Wide Web Consortium. (2018, 5 juni). *Web Content Accessibility
Guidelines (WCAG) 2.1*. W3C Recommendation. https://www.w3.org/TR/WCAG21/
