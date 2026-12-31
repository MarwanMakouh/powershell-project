# PSBar

[![Pester](https://github.com/MarwanMakouh/powershell-project/actions/workflows/pester.yml/badge.svg?branch=main)](https://github.com/MarwanMakouh/powershell-project/actions/workflows/pester.yml)
![Code coverage](https://img.shields.io/badge/code%20coverage-80%25-brightgreen)

PSBar is een PowerShell-module die een verspreide omgeving van
verbruikspunten (barlocaties) beheert vanaf één centrale host. Ze rolt
zichzelf uit via PowerShell Remoting, geeft rechten via AD-groepen,
synchroniseert de lokale SQLite-databases naar de centrale host en houdt met
geplande taken en een statuscontrole alles in het oog. De voorraadgegevens
(tellingen, leveringen, bestelvoorstellen) zijn wat door het systeem loopt;
het doel is het beheer en de automatisatie van de omgeving.

Gemaakt voor het vak System Automation & Scripting. Werkt op Windows
PowerShell 5.1 en PowerShell 7.

## Uitrol in twee commando's

Op de centrale host, als administrator, met de module geïmporteerd:

```powershell
$endpoints = @(
    @{ HostName = 'PSBAR-CAFE'; LocationName = 'Cafetaria' }
    @{ HostName = 'PSBAR-AFD1'; LocationName = 'Afdelingsbar' }
)
```

```powershell
Initialize-PSBarCentral -Endpoints $endpoints -ServiceAccount 'BAR\svc-psbar' -InstallModule
```

```powershell
Install-PSBar
```

Het eerste commando zet de centrale host klaar: configuratie, database,
rechten voor het serviceaccount en de module voor alle gebruikers. Het tweede
installeert PSBar op elk verbruikspunt, met zijn eigen configuratie,
database, catalogus en onderhoudstaak. Beide zijn veilig om opnieuw uit te
voeren. De vereisten, de geplande taken en het toevoegen van een
verbruikspunt staan in [docs/installatie.md](docs/installatie.md).

## Demo

`demo/Start-PSBarDemo.ps1` toont de hele flow op PSBAR-CENTRAL, stap voor
stap met een pauze na elke stap: de status van de verbruikspunten, een
telling op PSBAR-CAFE, de synchronisatie, het verbruik, het bestelvoorstel,
de export, het dagrapport en de status van de geplande taken.

```powershell
.\demo\Start-PSBarDemo.ps1
```

Om elke demo vanuit dezelfde toestand te beginnen, zet je op de
Hyper-V-host alle VM's terug naar een checkpoint:

```powershell
.\lab\Reset-PSBarLab.ps1 -CheckpointName 'Demo'
```

### Schermafbeeldingen

De schermafbeeldingen staan in [docs/images](docs/images); welke er
verwacht worden, staat in [docs/images/README.md](docs/images/README.md).

<!--
![Status van de verbruikspunten](docs/images/test-psbarendpoint.png)
![Synchronisatie](docs/images/sync-psbardata.png)
![Bestelvoorstel](docs/images/get-psbarorderproposal.png)
![Dagrapport](docs/images/dagrapport.png)
-->

## Documentatie

| Document | Inhoud |
|---|---|
| [Installatie](docs/installatie.md) | vereisten, uitrol, geplande taken, een verbruikspunt toevoegen, upgraden |
| [Configuratie](docs/configuratie.md) | elke sleutel van `PSBar.config.psd1`: type, standaard, betekenis, waar ze geldt |
| [Handleiding](docs/handleiding.md) | per rol wat je doet en met welke cmdlets |
| [Architectuur](docs/architectuur.md) | componenten, gegevensstromen, synchronisatie, databaseschema, rechtenmodel |
| [Ontwerpkeuzes](docs/design.md) | per technologische keuze de alternatieven, wat getest werd en waarom er gekozen werd |
| [Probleemoplossing](docs/probleemoplossing.md) | problemen die tijdens het bouwen voorkwamen, met oorzaak en oplossing |
| [Analyse](docs/analyse.md) | huidige situatie, SWOT, waarom het ontwerp werkt en schaalt |
| [AI-gebruik](docs/ai-gebruik.md) | hoe en waarvoor AI gebruikt werd bij dit project |
| [Roadmap](docs/roadmap.md) | de uitbreidingen na versie 1.0.0, hun status, en wat bewust niet gebouwd werd |
| [Lab](docs/lab.md) | de testomgeving `bar.lab` met vier VM's, opbouwen en testen |
| [Bronnen](docs/bronnen.md) | alle gebruikte bronnen in APA 7 |
| [Experimenten](experiments/README.md) | scripts die de technologische keuzes vergelijken |

In PowerShell zelf heeft elke cmdlet volledige help, met voorbeelden en onder
NOTES de rol, de host en wat er verandert:

```powershell
Get-Help about_PSBar
```

```powershell
Get-Help Sync-PSBarData -Full
```

## Overzicht

```
                 catalogus (wegschrijven)
   PSBAR-CENTRAL ───────────────────────────► verbruikspunt
   (centrale DB) ◄─────────────────────────── (lokale SQLite)
                 tellingen + leveringen (ophalen)

   Alle verbindingen worden geopend door PSBAR-CENTRAL.
```

Elk verbruikspunt werkt met een eigen database, ook zonder netwerk. De
centrale host haalt 's nachts de nieuwe tellingen en leveringen op; een rij
wordt op het verbruikspunt pas als gesynchroniseerd gemarkeerd nadat de
centrale host ze bewaard heeft. Meer in
[docs/architectuur.md](docs/architectuur.md).

| Rol | AD-groep (lab) | Doet |
|---|---|---|
| Teller | `PSBar-Tellers` | tellingen en leveringen op het verbruikspunt |
| Manager | `PSBar-Managers` | catalogus, verbruik, bestelvoorstel, synchronisatie |
| Admin | `PSBar-Admins` | uitrol, geplande taken, back-up en herstel |

## Tests

De Pester-tests draaien bij elke push in GitHub Actions, op Windows
PowerShell 5.1 en op PowerShell 7, samen met PSScriptAnalyzer. Een fout of
een waarschuwing van PSScriptAnalyzer laat de build falen.

| Versie | Tests | Code coverage van de module |
|---|---|---|
| 1.0.0 | 645 geslaagd, 0 mislukt (5.1 en 7) | 80,34 % op Windows PowerShell 5.1, 80,29 % op PowerShell 7 |
| 1.1.0 | 797 geslaagd, 0 mislukt (5.1 en 7) | 82,58 % op Windows PowerShell 5.1, 82,56 % op PowerShell 7 |
| 1.2.0 | 888 geslaagd, 0 mislukt (5.1 en 7) | 80,14 % op Windows PowerShell 5.1, 80,13 % op PowerShell 7 |
| 1.3.0 | 930 geslaagd, 0 mislukt (5.1 en 7) | 80,95 % op Windows PowerShell 5.1, 80,94 % op PowerShell 7 |
| 1.4.0 | 1043 geslaagd, 0 mislukt (5.1 en 7) | 78,30 % op Windows PowerShell 5.1, 78,28 % op PowerShell 7 |
| 1.4.1 | 1072 geslaagd, 0 mislukt (5.1 en 7) | 78,63 % op Windows PowerShell 5.1, 78,61 % op PowerShell 7 |
| 1.5.0 | 1139 geslaagd, 0 mislukt (5.1 en 7) | 80,17 % op Windows PowerShell 5.1, 80,15 % op PowerShell 7 |
| 1.5.1 | 807 geslaagd, 0 mislukt (5.1 en 7) | 80,17 % op Windows PowerShell 5.1, 80,15 % op PowerShell 7 |

De coverage telt welk deel van de commando's in `PSBar.psm1`, `Public/` en
`Private/` de tests uitvoeren; de meegeleverde PSSQLite telt niet mee. Elke
CI-run toont het actuele percentage in de samenvatting van de job. De badge
hierboven is vast en wordt per versie bijgewerkt.

Lokaal:

```powershell
.\Tests\Invoke-PSBarTests.ps1
```

```powershell
.\Tests\Invoke-PSBarTests.ps1 -CodeCoverage
```

De Lab-tests passen het lab echt aan en draaien op PSBAR-CENTRAL; zie
[docs/lab.md](docs/lab.md).

## Meegeleverde software

PSBar levert één module van derden mee, ongewijzigd, in `PSBar/vendor`:

| Onderdeel | Versie | Auteur | Licentie |
|---|---|---|---|
| [PSSQLite](https://github.com/RamblingCookieMonster/PSSQLite) | 1.1.0 | Warren Frame (RamblingCookieMonster) | MIT, zie de [licentie](https://github.com/RamblingCookieMonster/PSSQLite/blob/master/LICENSE) |
| System.Data.SQLite en SQLite (de DLL's in PSSQLite) | zoals meegeleverd in PSSQLite 1.1.0 | SQLite-ontwikkelaars | publiek domein |

De MIT-licentie laat toe om PSSQLite te gebruiken, aan te passen en verder
te verspreiden, op voorwaarde dat de copyrightvermelding en de licentietekst
meegeleverd worden. Het pakket van de PowerShell Gallery bevat die tekst zelf
niet, alleen een link; daarom staat ze in
[`PSBar/vendor/PSSQLite/LICENSE`](PSBar/vendor/PSSQLite/LICENSE).
`Install-PSBar` kopieert ze mee naar elke barlocatie, naast PSSQLite.

De bestanden komen uit het pakket `PSSQLite 1.1.0` van de PowerShell Gallery
(de SHA512-hash is gecontroleerd met die van de Gallery), in dezelfde
mapstructuur als `Save-Module -Name PSSQLite -Path PSBar/vendor`. Ze worden
niet aangepast, niet geanalyseerd door PSScriptAnalyzer en zonder
regeleindeconversie bewaard (`.gitattributes`).

Optioneel: [ImportExcel](https://github.com/dfinke/ImportExcel) voor de
export naar Excel. Zonder ImportExcel schrijft PSBar CSV-bestanden.
