# Experimenten

Kleine scripts die de technologische keuzes van PSBar vergelijken met een
alternatief. Elk script hangt van niets anders af en schrijft zijn resultaat
als JSON naar `experiments/results/`, met de PowerShell-editie in de naam:

```
results/Compare-SqliteProvider-Desktop-20261206-141500.json   (Windows PowerShell 5.1)
results/Compare-SqliteProvider-Core-20261206-141812.json      (PowerShell 7)
```

Elk bestand bevat de omgeving (PowerShell-versie, editie, besturingssysteem,
.NET-versie, 32/64 bit), de parameters en de ruwe meetwaarden. De conclusies
trek je zelf, bijvoorbeeld in [docs/analyse.md](../docs/analyse.md).

## Overzicht

| Script | Vergelijkt | Keuze in PSBar | Vraagt |
|---|---|---|---|
| `Compare-SqliteProvider.ps1` | PSSQLite tegenover Microsoft.Data.Sqlite: 5000 inserts met parameters, werkt het op 5.1 en 7, aantal installatiestappen | PSSQLite | `-Install` eenmalig: internet naar `api.nuget.org` |
| `Compare-StorageFormat.ps1` | SQLite tegenover één JSON-bestand: twee processen schrijven tegelijk 500 records | SQLite | niets |
| `Compare-BackupMethod.ps1` | `Copy-Item` tegenover `VACUUM INTO` (en de Online Backup API) terwijl een tweede proces schrijft, 20 keer, met `PRAGMA integrity_check` | de Online Backup API, op 5.1 en 7 | niets |
| `Compare-MailMethod.ps1` | `Send-MailMessage` tegenover `System.Net.Mail.SmtpClient` (SMTP en PickupDirectory), met de waarschuwingen over verouderde functies | `SmtpClient` | niets: een SMTP-testserver op 127.0.0.1 zit in het script |
| `Compare-ExcelExport.ps1` | ImportExcel tegenover Excel via COM: Office nodig, duur, achtergebleven Excel-processen | ImportExcel | ImportExcel en/of Excel; zonder wordt dat genoteerd |

PSSQLite komt uit `PSBar/vendor` van deze repository, dus de scripts werken
vanuit een checkout zonder extra installatie.

## Uitvoeren

Open PowerShell in de root van de repository. Voer elk script uit in
**Windows PowerShell 5.1** en in **PowerShell 7**: dat zijn twee aparte
resultaatbestanden, en precies het verschil tussen beide is vaak het
interessante.

```powershell
Set-Location C:\PSBar
```

### 1. SQLite-provider

De eerste keer met `-Install`: dat downloadt Microsoft.Data.Sqlite en zijn
afhankelijkheden van nuget.org naar `experiments/lib/<editie>` (niet in git).
Elk uitgevoerde stap staat in `InstallSteps` van het resultaat.

```powershell
powershell.exe -NoProfile -File .\experiments\Compare-SqliteProvider.ps1 -Install
```

```powershell
pwsh -NoProfile -File .\experiments\Compare-SqliteProvider.ps1 -Install
```

Daarna kan het zonder `-Install`. Andere aantallen: `-RowCount 20000`.

### 2. Opslagformaat

Start twee extra PowerShell-processen die tegelijk schrijven. Ze wachten op
hetzelfde starttijdstip, zodat ze echt overlappen.

```powershell
powershell.exe -NoProfile -File .\experiments\Compare-StorageFormat.ps1
```

```powershell
pwsh -NoProfile -File .\experiments\Compare-StorageFormat.ps1
```

Belangrijk in het resultaat: `FileReadable`, `RecordsLost` en `WriterFailures`.

### 3. Back-upmethode

Duurt een paar minuten (20 rondes). Onder Windows PowerShell 5.1 staat
`VacuumInto` op "not supported": PSSQLite laadt daar SQLite 3.8.8.3, en
`VACUUM INTO` bestaat pas sinds 3.27. Daarom gebruikt PSBar overal de Online
Backup API, op 5.1 en op 7.

```powershell
powershell.exe -NoProfile -File .\experiments\Compare-BackupMethod.ps1
```

```powershell
pwsh -NoProfile -File .\experiments\Compare-BackupMethod.ps1
```

Belangrijk: `Summary` met per methode `CopiesOk` en `CopiesBroken`, en die laatste opgesplitst in `CopiesUnreadable` (kon niet geopend worden) en `CopiesFailedIntegrity` (geopend, maar `integrity_check` niet ok). Een kapotte kopie is een verwacht resultaat: het script vangt de fout op en telt ze, zonder rode tekst.

### 4. Mailmethode

Er vertrekt geen mail: het script start zelf een SMTP-server op 127.0.0.1 en
schrijft de PickupDirectory-mails in een tijdelijke map.

```powershell
powershell.exe -NoProfile -File .\experiments\Compare-MailMethod.ps1
```

```powershell
pwsh -NoProfile -File .\experiments\Compare-MailMethod.ps1
```

Belangrijk: `Warnings` en `ObsoleteAttribute` per methode.

### 5. Excel-export

ImportExcel installeren als het ontbreekt (alleen voor de huidige gebruiker):

```powershell
Install-Module -Name ImportExcel -Scope CurrentUser
```

```powershell
powershell.exe -NoProfile -File .\experiments\Compare-ExcelExport.ps1
```

```powershell
pwsh -NoProfile -File .\experiments\Compare-ExcelExport.ps1 -StopLeftoverExcel
```

Zonder Excel op de machine noteert het script "Office needed and not present"
bij de COM-varianten; voer het dan ook eens uit op een machine met Office.
Excel-processen die al draaiden voor het script startte, worden nooit
aangeraakt. Met `-StopLeftoverExcel` stopt het alleen de processen die het
zelf achterliet.

## Eerlijk vergelijken

- Sluit andere zware programma's, en voer een script een paar keer uit: de
  eerste run is trager, omdat .NET de assemblies dan nog laadt en compileert.
- De duur hangt af van de schijf. Vergelijk alleen metingen van dezelfde
  machine.
- `Compare-StorageFormat` en `Compare-BackupMethod` hangen af van hoe de twee
  processen toevallig overlappen. Verhoog `-RecordCount` of `-Iterations`
  voor een betrouwbaarder beeld.
- De scripts maken hun bestanden in een tijdelijke map en ruimen die op het
  einde op. Alleen het resultaat in `results/` blijft.
