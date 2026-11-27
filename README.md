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
  de SQLite-databases
- [ImportExcel](https://www.powershellgallery.com/packages/ImportExcel):
  rapporten en import/export naar Excel zonder dat Excel geïnstalleerd is
- [Pester 5](https://www.powershellgallery.com/packages/Pester): tests

## Installatie

Volgt.

## Gebruik

Volgt.

## Lab

De testomgeving (domein `bar.lab` met vier VM's) is beschreven in
[docs/lab.md](docs/lab.md).
