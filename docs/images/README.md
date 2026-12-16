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
| `dashboard-tellen.png` | ontwerp van het tabblad Tellen (versie 1.5.0), met een rode ongeldige cel | ontwerp, zie hieronder |
| `dashboard-laden.png` | ontwerp van Tellen terwijl de gegevens laden (skeleton loading) | ontwerp, zie hieronder |
| `dashboard-voorraad.png` | ontwerp van Voorraad op de centrale host, met het paneel Nieuw product | ontwerp, zie hieronder |
| `dashboard-bestellen.png` | ontwerp van het tabblad Bestellen, met het bestelvoorstel | ontwerp, zie hieronder |
| `dashboard-status.png` | ontwerp van het tabblad Status als hostlijst | ontwerp, zie hieronder |

De vijf dashboard-afbeeldingen zijn het ontwerp (mockup) van versie 1.5.0,
getekend in HTML vóór de code bestond, met voorbeeldgegevens (keuze 20 in
[design.md](../design.md)). Het echte venster volgt dit ontwerp. Wil je ze
vervangen door schermafbeeldingen uit het lab, gebruik dan dezelfde namen en
`Show-PSBarDashboard` op PSBAR-CAFE (Tellen) en PSBAR-CENTRAL (de andere).
De schermafbeeldingen van versie 1.4.0 staan bij de tag `v1.4.0`.

Tips:

- Neem de schermafbeelding van een PowerShell-venster van ongeveer 120
  tekens breed, zodat de tabellen niet afbreken.
- Gebruik PNG, en geen namen of wachtwoorden die niet in het lab thuishoren.
