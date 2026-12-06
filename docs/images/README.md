# Schermafbeeldingen

Plaats hier de schermafbeeldingen voor de README en de documentatie. Haal
daarna in `README.md` het commentaar (`<!--` en `-->`) rond de afbeeldingen
weg.

| Bestand | Wat erop staat | Commando |
|---|---|---|
| `test-psbarendpoint.png` | de status van alle hosts, alle `Healthy` | `Test-PSBarEndpoint -IncludeCentral \| Format-Table HostName, Status, InstalledVersion, LastSyncUtc, TaskState` |
| `sync-psbardata.png` | een synchronisatie met nieuwe tellingen | `Sync-PSBarData \| Format-Table` |
| `get-psbarorderproposal.png` | een bestelvoorstel | `Get-PSBarOrderProposal \| Format-Table` |
| `dagrapport.png` | het dagrapport, geopend in een mailprogramma | het nieuwste `.eml`-bestand in `Mail.PickupDirectory` |

Tips:

- Neem de schermafbeelding van een PowerShell-venster van ongeveer 120
  tekens breed, zodat de tabellen niet afbreken.
- Gebruik PNG, en geen namen of wachtwoorden die niet in het lab thuishoren.
