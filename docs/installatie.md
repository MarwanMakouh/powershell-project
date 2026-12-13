# Installatie

Dit document beschrijft hoe je PSBar uitrolt in een domein: één centrale host
en een of meer verbruikspunten (barlocaties). Voor het opbouwen van de
testomgeving zelf, zie [lab.md](lab.md).

## Vereisten

### Omgeving

| Onderdeel | Vereiste |
|---|---|
| Domein | Alle hosts zijn lid van hetzelfde AD-domein (in het lab `bar.lab`). |
| DNS | Elke host heeft een A-record. Zonder A-record faalt Kerberos en dus ook remoting. |
| Besturingssysteem | Windows Server met Windows PowerShell 5.1. PowerShell 7 is niet nodig. |
| Remoting | WinRM staat aan op elk verbruikspunt (standaard op Windows Server). |
| Klok | De klokken wijken minder dan 5 minuten af (Kerberos); PSBar waarschuwt vanaf `ClockSkewThresholdSeconds`. |
| Schijf | Minstens 200 MB vrij op de systeemschijf van elk verbruikspunt. |

`Install-PSBar` controleert DNS, WinRM, de PowerShell-versie, de
beheerdersrechten en de vrije schijfruimte per host voor het iets kopieert.
Een host die niet klaar is, krijgt de status `NotReady` met de reden.

### AD-groepen en accounts

| Object | Doel |
|---|---|
| `PSBar-Tellers` | rol Teller: barmedewerkers |
| `PSBar-Managers` | rol Manager: beheer van catalogus en bestellingen |
| `PSBar-Admins` | rol Admin: uitrol, taken, herstel |
| `svc-psbar` | serviceaccount van de nachtelijke taak, lid van `PSBar-Managers`, **geen** beheerder |

De namen staan in `Roles` en `ServiceAccount` van de configuratie en zijn dus
aanpasbaar. In het lab maakt `lab/Initialize-PSBarLabDirectory.ps1` ze aan.

Het account waarmee je installeert, is lokaal beheerder op alle hosts en lid
van `PSBar-Admins`. Een nieuw groepslidmaatschap telt pas na opnieuw
aanmelden.

### Software

| Module | Waar | Nodig voor |
|---|---|---|
| PSSQLite 1.1.0 | meegeleverd in `PSBar/vendor` | de databases; niets te installeren |
| ImportExcel | centrale host, optioneel | export van het bestelvoorstel naar Excel; zonder valt PSBar terug op CSV |
| Pester 6 | ontwikkelmachine | de tests |

ImportExcel installeer je voor alle gebruikers, zodat ook het serviceaccount
de module vindt:

```powershell
Install-Module -Name ImportExcel -Scope AllUsers
```

## Volledige uitrol in twee commando's

Kopieer de map `PSBar` naar de centrale host, bijvoorbeeld naar
`C:\PSBar\PSBar`, en open PowerShell **als administrator**.

```powershell
Import-Module C:\PSBar\PSBar\PSBar.psd1
```

```powershell
$endpoints = @(
    @{ HostName = 'PSBAR-CAFE'; LocationName = 'Cafetaria' }
    @{ HostName = 'PSBAR-AFD1'; LocationName = 'Afdelingsbar' }
)
```

**1. De centrale host klaarzetten:**

```powershell
Initialize-PSBarCentral -Endpoints $endpoints -ServiceAccount 'BAR\svc-psbar' -InstallModule `
    -SupplierCsv C:\PSBar\PSBar\Data\demo\suppliers.csv -ProductCsv C:\PSBar\PSBar\Data\demo\products.csv
```

Dit schrijft `C:\ProgramData\PSBar\PSBar.config.psd1`, registreert de
Event Log-bron, maakt de centrale database, laadt de catalogus uit de
CSV-bestanden, geeft het serviceaccount schrijfrechten op de PSBar-mappen,
beveiligt de map voor credentials en installeert de module voor alle
gebruikers in `C:\Program Files\WindowsPowerShell\Modules\PSBar\<versie>`.
Zonder `-SupplierCsv` en `-ProductCsv` blijft de catalogus leeg.

**2. De verbruikspunten uitrollen:**

```powershell
Install-PSBar | Format-Table HostName, Status, PreviousVersion, Version, Message -AutoSize -Wrap
```

Per verbruikspunt kopieert dit PSSQLite en PSBar, schrijft het de
configuratie van dat verbruikspunt, maakt het de lokale database, laadt het
de catalogus, geeft het het serviceaccount de nodige rechten en registreert
het de onderhoudstaak. De status is `Installed`, `Upgraded`, `UpToDate`,
`NotReady` of `Failed`.

Beide commando's zijn idempotent: opnieuw uitvoeren verandert alleen wat
ontbreekt. Gebruik eerst `-WhatIf` om te zien wat er zou gebeuren.

## De geplande taken registreren

| Taak | Host | Account | Tijdstip | Doet |
|---|---|---|---|---|
| `\PSBar\PSBar DailyRun` | centrale host | serviceaccount | `ScheduleTime` (02:30) | synchronisatie, minimumvoorraad, bestelvoorstel, dagrapport |
| `\PSBar\PSBar Maintenance` | elke host | SYSTEM | een uur later | integriteitscontrole, back-up, opruimen |

Op de verbruikspunten registreert `Install-PSBar` de onderhoudstaak al. Op de
centrale host registreer je beide taken zelf, als administrator:

```powershell
Register-PSBarTask -Type DailyRun -Credential (Get-Credential -UserName 'BAR\svc-psbar' -Message 'Wachtwoord van svc-psbar')
```

```powershell
Register-PSBarTask -Type Maintenance
```

Het wachtwoord gaat rechtstreeks naar Task Scheduler; PSBar bewaart het
nergens. `Register-PSBarTask` geeft het serviceaccount het recht "Log on as
a batch job", zonder dat recht start de taak niet. Na een wachtwoordwijziging
voer je hetzelfde commando opnieuw uit met `-Force`.

Verstuurt de nachtelijke taak mail via een SMTP-server met aanmelding, sla
dan de SMTP-credential op **als het serviceaccount**. DPAPI versleutelt ze
voor de gebruiker die ze opslaat, dus alleen dat account kan ze lezen (zie
`Get-Help Save-PSBarCredential -Examples`). Vul daarna `Mail.CredentialName`
in de configuratie in.

## Overschakelen naar een gMSA (versie 1.3.0)

In plaats van `svc-psbar` kan de nachtelijke run draaien als een group
managed service account (gMSA): een account waarvan de domeincontrollers het
wachtwoord maken en vervangen, zodat niemand het kent. De afweging staat in
[design.md](design.md#17-svc-psbar-of-een-gmsa-versie-130). Schrijf het
account altijd met de `$` op het einde: daaraan herkent PSBar een gMSA.

**1. De gMSA aanmaken en installeren.** In het lab doet
`lab/New-PSBarLabGmsa.ps1` dat vanaf de Hyper-V-host (zie
[lab.md](lab.md#de-gmsa-voor-de-dagelijkse-run-versie-130)): een
KDS-rootsleutel, de gMSA `gmsa-psbar` die alleen PSBAR-CENTRAL mag gebruiken,
lid van `PSBar-Managers`, en `Install-ADServiceAccount` op PSBAR-CENTRAL.
Controleer op de centrale host:

```powershell
Test-ADServiceAccount -Identity 'gmsa-psbar$'
```

Dat moet `True` geven.

**2. De configuratie aanpassen**, op de centrale host als administrator.
`Set-PSBarConfig` verandert alleen deze sleutel; de rest, zoals `Mail`, blijft
zoals hij was:

```powershell
Set-PSBarConfig -ServiceAccount 'BAR\gmsa-psbar$'
```

**3. De taak opnieuw registreren**, zonder `-Credential`: een gMSA heeft geen
wachtwoord om mee te geven.

```powershell
Register-PSBarTask -Type DailyRun
```

De taak krijgt de gMSA als account (LogonType Password, zonder wachtwoord). De
gMSA krijgt het recht "Log on as a batch job" en Modify op de mappen waarin
de nachtelijke run schrijft (`DataPath`, `LogPath`, `ExportPath` en
`%ProgramData%\PSBar\runs`). De map met geheimen wordt beperkt tot SYSTEM,
Administrators en de gMSA. Geef je toch `-Credential` mee, dan negeert
`Register-PSBarTask` die met een waarschuwing.

**4. De verbruikspunten bijwerken**, zodat de gMSA er mag verbinden (lid van
Remote Management Users) en Modify heeft op de datamap:

```powershell
Install-PSBar -Force
```

**5. Controleren:**

```powershell
Test-PSBarEndpoint -IncludeCentral
```

Kan de centrale host het wachtwoord van de gMSA niet ophalen, dan toont de
centrale host een `Warning` met `ServiceAccount:` in `Issues`. De labtest
`Tests/Lab/Gmsa.Lab.Tests.ps1` start de taak meteen en controleert dat ze als
de gMSA draaide en beide verbruikspunten bereikte.

**Let op met de mail.** Een credential van `Save-PSBarCredential` is
versleuteld voor het account dat ze opsloeg. Zonder wachtwoord kan niemand een
PowerShell-venster als de gMSA starten, dus `Mail.CredentialName` werkt niet
met een gMSA. Gebruik dan een SMTP-server zonder aanmelding, of `PickupDirectory`
(onder `ExportPath`, waar de gMSA mag schrijven), of blijf bij `svc-psbar`.

### Terug naar svc-psbar

Dezelfde stappen, met het gewone account. Nu is het wachtwoord wel nodig:

```powershell
Set-PSBarConfig -ServiceAccount 'BAR\svc-psbar'
```

```powershell
Register-PSBarTask -Type DailyRun -Credential (Get-Credential -UserName 'BAR\svc-psbar' -Message 'Wachtwoord van svc-psbar')
```

```powershell
Install-PSBar -Force
```

De rechten van de gMSA op de mappen en de verbruikspunten blijven staan; ze
geven geen toegang zolang geen taak als de gMSA draait. Wil je ze weg, haal de
gMSA dan uit Remote Management Users op de verbruikspunten, en verwijder hem
in AD (`Remove-ADServiceAccount`) als hij nergens meer gebruikt wordt.

## Controleren

```powershell
Test-PSBarEndpoint -IncludeCentral | Format-Table HostName, Status, InstalledVersion, TaskState, LastSyncUtc
```

```powershell
Start-ScheduledTask -TaskPath '\PSBar\' -TaskName 'PSBar DailyRun'
```

Elke host hoort `Healthy` te zijn. Direct na de installatie zijn twee
meldingen normaal: `Sync:` (nog nooit gesynchroniseerd) en `Backup:` (nog
geen back-up). Ze verdwijnen na de eerste nachtelijke run en het eerste
onderhoud.

## Een verbruikspunt toevoegen

Voorwaarden voor de nieuwe host: lid van het domein, een A-record in DNS,
WinRM aan, Windows PowerShell 5.1.

1. Voeg het verbruikspunt toe aan `Endpoints` in
   `C:\ProgramData\PSBar\PSBar.config.psd1` op de centrale host:

   ```powershell
   Endpoints = @(
       @{ HostName = 'PSBAR-CAFE'; LocationName = 'Cafetaria' },
       @{ HostName = 'PSBAR-AFD1'; LocationName = 'Afdelingsbar' },
       @{ HostName = 'PSBAR-AFD2'; LocationName = 'Sportbar' }
   )
   ```

   Pas het bestand zelf aan. `Set-PSBarConfig` wijzigt `Endpoints` bewust
   niet, en `Initialize-PSBarCentral -Force` zou ook je Mail-instellingen
   terugzetten.

2. Laad de configuratie opnieuw en rol alleen de nieuwe host uit:

   ```powershell
   Get-PSBarConfig -Force
   ```

   ```powershell
   Install-PSBar -ComputerName PSBAR-AFD2
   ```

   `Install-PSBar` maakt de rij in de tabel `Location` aan en geeft het
   verbruikspunt zijn `LocationId`.

3. Controleer de nieuwe host:

   ```powershell
   Test-PSBarEndpoint -ComputerName PSBAR-AFD2
   ```

Meer is niet nodig. `Sync-PSBarData` en de nachtelijke run nemen standaard
elk verbruikspunt uit `Endpoints` mee.

## Een nieuwe versie uitrollen

Kopieer de nieuwe map `PSBar` naar de centrale host, importeer ze en voer
dezelfde twee commando's uit, met dezelfde parameters als bij de installatie
maar zonder de CSV-bestanden en zonder `-Force`:

```powershell
Initialize-PSBarCentral -Endpoints $endpoints -ServiceAccount 'BAR\svc-psbar' -InstallModule
```

```powershell
Install-PSBar
```

Een identieke configuratie blijft `Unchanged`; `-InstallModule` kopieert
alleen gewijzigde bestanden. De verbruikspunten krijgen de status
`Upgraded`. De vorige versie blijft op elke host staan, zodat teruggaan
mogelijk is.

Heb je de configuratie met de hand aangepast (bijvoorbeeld `Mail`), dan
verschilt ze van wat `Initialize-PSBarCentral` zou schrijven en stopt het
commando zonder iets te wijzigen. Installeer de module dan rechtstreeks met
de interne functie die `-InstallModule` gebruikt:

```powershell
& (Get-Module PSBar) { Copy-PSBarModule }
```
