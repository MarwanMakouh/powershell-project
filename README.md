# PSBar

## Wat is PSBar

PSBar is een PowerShell-module die een verspreide omgeving van
verbruikspunten (barlocaties) centraal beheert: uitrol via remoting,
autorisatie via AD-groepen, synchronisatie van lokale SQLite-databases naar
een centrale host, geplande taken en statuscontrole.
Voorraadbeheer is de data die door het systeem loopt; het project is
gemaakt voor het vak System Automation & Scripting.

## Architectuur

Er is één centrale host en meerdere verbruikspunten. Elk verbruikspunt heeft
een eigen lokale SQLite-database en blijft dus werken als de centrale host
even niet bereikbaar is.

Er zijn twee gegevensstromen:

| Stroom | Richting | Inhoud |
|---|---|---|
| Catalogus | centraal → verbruikspunt | producten, prijzen, eenheden |
| Tellingen en leveringen | verbruikspunt → centraal | voorraadtellingen en ontvangen leveringen |

Beide stromen worden **gestart door de centrale host**. De centrale host
maakt via PowerShell Remoting verbinding met elk verbruikspunt, zet de
catalogus klaar en haalt de nieuwe tellingen en leveringen op.
Verbruikspunten duwen niets: ze maken zelf nooit een verbinding naar de
centrale host.

```
                 catalogus (wegschrijven)
   PSBAR-CENTRAL ───────────────────────────► verbruikspunt
   (centrale DB) ◄─────────────────────────── (lokale SQLite)
                 tellingen + leveringen (ophalen)

   Alle verbindingen worden geopend door PSBAR-CENTRAL.
```

## Vereisten

- Windows PowerShell 5.1 (ook op de servers, want de code draait daar via
  remoting)
- [PSSQLite](https://www.powershellgallery.com/packages/PSSQLite): toegang tot
  de SQLite-databases. **Meegeleverd** in `PSBar/vendor/PSSQLite/1.1.0`, dus
  niet apart te installeren (zie [Meegeleverde software](#meegeleverde-software))
- [ImportExcel](https://www.powershellgallery.com/packages/ImportExcel):
  rapporten en import/export naar Excel zonder dat Excel geïnstalleerd is
- [Pester 6](https://www.powershellgallery.com/packages/Pester): tests

## Meegeleverde software

PSBar levert één module van derden mee, ongewijzigd, in `PSBar/vendor`:

| Onderdeel | Versie | Auteur | Licentie |
|---|---|---|---|
| [PSSQLite](https://github.com/RamblingCookieMonster/PSSQLite) | 1.1.0 | Warren Frame (RamblingCookieMonster) | MIT, zie de [licentie](https://github.com/RamblingCookieMonster/PSSQLite/blob/master/LICENSE) |
| System.Data.SQLite en SQLite (de DLL's in PSSQLite) | zoals meegeleverd in PSSQLite 1.1.0 | SQLite-ontwikkelaars | publiek domein |

De MIT-licentie laat toe om PSSQLite te gebruiken, aan te passen en verder
te verspreiden, ook in een ander project, op voorwaarde dat de
copyrightvermelding en de licentietekst meegeleverd worden. Het pakket van
de PowerShell Gallery bevat die tekst zelf niet, alleen een link; daarom
staat ze in [`PSBar/vendor/PSSQLite/LICENSE`](PSBar/vendor/PSSQLite/LICENSE),
overgenomen van de link hierboven. `Install-PSBar` kopieert ze mee naar elke
barlocatie, naast PSSQLite. SQLite en System.Data.SQLite zijn publiek domein: daarvoor
gelden geen voorwaarden.

De bestanden komen uit het pakket `PSSQLite 1.1.0` van de PowerShell Gallery
(de SHA512-hash is gecontroleerd met die van de Gallery), in dezelfde
mapstructuur als `Save-Module -Name PSSQLite -Path PSBar/vendor`. Ze worden
niet aangepast, niet geanalyseerd door PSScriptAnalyzer en zonder
regeleindeconversie bewaard (`.gitattributes`).

## Installatie

Volgt.

## Gebruik

Elke cmdlet heeft volledige help, met voorbeelden. Een overzicht van de
module, de rollen, de twee gegevensstromen en de belangrijkste cmdlets per
rol:

```powershell
Get-Help about_PSBar
```

De help van een cmdlet, met alle parameters, voorbeelden en notities (welke
rol, op welke host, wat er verandert):

```powershell
Get-Help Sync-PSBarData -Full
```

## Lab

De testomgeving (domein `bar.lab` met vier VM's) is beschreven in
[docs/lab.md](docs/lab.md).
