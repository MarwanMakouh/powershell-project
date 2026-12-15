# Schermafbeeldingen

Plaats hier de schermafbeeldingen voor de README en de documentatie. Haal
daarna in `README.md` en `docs/handleiding.md` het commentaar (`<!--` en
`-->`) rond de afbeeldingen weg.

| Bestand | Wat erop staat | Commando |
|---|---|---|
| `test-psbarendpoint.png` | de status van alle hosts, alle `Healthy` | `Test-PSBarEndpoint -IncludeCentral \| Format-Table HostName, Status, InstalledVersion, LastSyncUtc, TaskState` |
| `sync-psbardata.png` | een synchronisatie met nieuwe tellingen | `Sync-PSBarData \| Format-Table` |
| `get-psbarorderproposal.png` | een bestelvoorstel | `Get-PSBarOrderProposal \| Format-Table` |
| `dagrapport.png` | het dagrapport, geopend in een mailprogramma | het nieuwste `.eml`-bestand in `Mail.PickupDirectory` |
| `dashboard-tellen.png` | het tabblad Tellen, met een rode ongeldige cel | `Show-PSBarDashboard` op PSBAR-CAFE |
| `dashboard-voorraad.png` | het tabblad Voorraad, met rode en grijze regels | `Show-PSBarDashboard` op PSBAR-CAFE |
| `dashboard-bestellen.png` | het tabblad Bestellen, met het bestelvoorstel | `Show-PSBarDashboard` op PSBAR-CENTRAL |
| `dashboard-status.png` | het tabblad Status, met een groene en een rode host | `Show-PSBarDashboard` op PSBAR-CENTRAL, met PSBAR-AFD1 uit |

De vier dashboard-afbeeldingen tonen de look van versie 1.4.0. Maak ze
opnieuw na de labtest van versie 1.4.1 (testplan G), met dezelfde namen.

Tips:

- Neem de schermafbeelding van een PowerShell-venster van ongeveer 120
  tekens breed, zodat de tabellen niet afbreken.
- Gebruik PNG, en geen namen of wachtwoorden die niet in het lab thuishoren.
