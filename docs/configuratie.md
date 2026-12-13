# Configuratie

Elke host heeft één configuratiebestand,
`C:\ProgramData\PSBar\PSBar.config.psd1`. Het is een PowerShell-databestand:
alleen letterlijke waarden, geen variabelen of commando's. Een voorbeeld met
uitleg per sleutel staat in
[`Config/PSBar.config.example.psd1`](../Config/PSBar.config.example.psd1).

## Hoe het bestand gevonden en gelezen wordt

`Get-PSBarConfig` zoekt in deze volgorde en neemt het eerste bestand dat
bestaat:

1. het pad in `Get-PSBarConfig -Path`;
2. het pad in de omgevingsvariabele `PSBAR_CONFIG`;
3. `%ProgramData%\PSBar\PSBar.config.psd1`.

Daarna:

- krijgen ontbrekende optionele sleutels hun standaardwaarde;
- worden `%NAAM%`-omgevingsvariabelen in `DataPath`, `LogPath` en
  `ExportPath` uitgebreid;
- controleert `Test-PSBarConfig` alles. Een ongeldige configuratie geeft één
  fout met elk probleem; een onbekende sleutel geeft een waarschuwing (een
  tikfout?).

Het resultaat blijft in de sessie bewaard. Na een wijziging aan het bestand:
`Get-PSBarConfig -Force`.

## Wie schrijft het bestand

| Host | Geschreven door | Wijzigen |
|---|---|---|
| centrale host | `Initialize-PSBarCentral` | met de hand, of `Set-PSBarConfig` voor enkelvoudige waarden |
| verbruikspunt | `Install-PSBar`, vanuit de centrale configuratie | op de centrale host, daarna `Install-PSBar -Force` |

Een verbruikspunt krijgt `HostRole = 'Endpoint'`, zijn eigen `LocationName` en
`LocationId`, een lege `Endpoints` en een kopie van `DataPath`, `LogPath`,
`LogLevel`, `EventLogSource`, `ThrottleLimit`, `ClockSkewThresholdSeconds`,
`Categories`, `Roles`, `Mail`, `ScheduleTime`, `BackupRetentionDays` en
`ServiceAccount`. Een wijziging die je op een verbruikspunt zelf maakt, gaat
verloren bij de volgende installatie.

**Nooit wachtwoorden in dit bestand.** Een SMTP-account staat versleuteld in
`C:\ProgramData\PSBar\secrets` (zie `Save-PSBarCredential`); de configuratie
bevat alleen de naam ervan.

## Sleutels

"Geldt op" zegt waar de waarde gebruikt wordt: **C** = centrale host,
**V** = verbruikspunt, **C+V** = beide. Een sleutel zonder standaardwaarde is
verplicht.

### Algemeen

| Sleutel | Type | Standaard | Geldt op | Betekenis |
|---|---|---|---|---|
| `HostRole` | string | verplicht | C+V | `Central` of `Endpoint`. Bepaalt welke cmdlets op deze host werken. |
| `LocationName` | string | verplicht, mag leeg | V | Naam van het verbruikspunt, bijvoorbeeld `Cafetaria`. Leeg op de centrale host, verplicht ingevuld op een verbruikspunt. |
| `LocationId` | string (GUID) | verplicht, mag leeg | V | Id van de rij in de tabel `Location`. Ingevuld door `Install-PSBar`; leeg op de centrale host. |
| `DataPath` | string | verplicht | C+V | Map van de SQLite-database (`psbar.db`). `%NAAM%` toegelaten, bijvoorbeeld `'%ProgramData%\PSBar\data'`. |
| `LogPath` | string | verplicht | C+V | Map van de logbestanden `psbar-JJJJ-MM-DD.log`. `%NAAM%` toegelaten. |
| `LogLevel` | string | verplicht | C+V | Laagste niveau dat gelogd wordt: `Debug`, `Info`, `Warning` of `Error`. |
| `EventLogSource` | string | verplicht | C+V | Bron in het Application-eventlog voor waarschuwingen (event 2000) en fouten (event 3000). |
| `Categories` | string[] | verplicht | C | Toegelaten productcategorieën, minstens één, elk één keer. Wordt gekopieerd, maar alleen centraal gebruikt (catalogusbeheer). |
| `Roles` | hashtable | verplicht | C+V | Per rol (`Teller`, `Manager`, `Admin`) een of meer AD-groepen, bijvoorbeeld `@{ Teller = @('BAR\PSBar-Tellers'); ... }`. |

### Uitrol en synchronisatie

| Sleutel | Type | Standaard | Geldt op | Betekenis |
|---|---|---|---|---|
| `Endpoints` | hashtable[] | verplicht | C | De verbruikspunten, elk met `HostName` en `LocationName`. `@()` op een verbruikspunt, en niet gebruikt bij `EndpointSource = 'ADGroup'`. |
| `EndpointSource` | `'Config'` of `'ADGroup'` | `'Config'` | C | Waar de lijst van verbruikspunten vandaan komt: `Endpoints` hierboven, of de computers in de AD-groep `EndpointGroup` met hun beschrijving als `LocationName` (versie 1.2.0). |
| `EndpointGroup` | string | `'PSBar-Endpoints'` | C | De AD-groep van de verbruikspunten, zonder domein: letters, cijfers, spatie, punt, koppelteken en liggend streepje, hoogstens 64 tekens. Alleen gebruikt bij `EndpointSource = 'ADGroup'`. |
| `ThrottleLimit` | int ≥ 1 | verplicht | C | Hoeveel hosts tegelijk gecontacteerd worden (uitrol, synchronisatie, statuscontrole). |
| `ClockSkewThresholdSeconds` | int ≥ 1 | verplicht | C | Toegelaten klokverschil met een verbruikspunt, in seconden. Meer geeft een waarschuwing bij synchronisatie en statuscontrole. |
| `SyncBatchSize` | int 1–10000 | `500` | C | Maximum aantal tellingen plus leveringen per ronde van één verbruikspunt. |
| `StaleSyncHours` | int 1–8760 | `26` | C | Uren zonder geslaagde synchronisatie voor een waarschuwing. 26 = dagelijks plus twee uur marge. |
| `ServiceAccount` | string `DOMEIN\naam` | geen (optioneel) | C+V | Account van de nachtelijke taak. Krijgt schrijfrechten op de PSBar-mappen, op de verbruikspunten lidmaatschap van Remote Management Users, en wordt nooit beheerder. Een gMSA schrijf je met `$` op het einde, bijvoorbeeld `'BAR\gmsa-psbar$'` (versie 1.3.0). Wijzigen met `Set-PSBarConfig -ServiceAccount`. |

### Geplande taken en onderhoud

| Sleutel | Type | Standaard | Geldt op | Betekenis |
|---|---|---|---|---|
| `ScheduleTime` | string `HH:mm` | `'02:30'` | C+V | Lokale tijd van de nachtelijke run (centraal). De onderhoudstaak loopt een uur later, op elke host. |
| `ProposalDays` | string[] | `@('Monday')` | C | Dagen (Engelse namen) waarop de nachtelijke run een bestelvoorstel maakt en meestuurt. `@()` = nooit. |
| `BackupRetentionDays` | int 1–365 | `7` | C+V | Dagen dat back-ups en logbestanden bewaard blijven. De drie nieuwste back-ups blijven altijd. |
| `ExportPath` | string | `'%ProgramData%\PSBar\export'` | C | Map voor geëxporteerde bestelvoorstellen. `%NAAM%` toegelaten. |
| `ActivityLearningRate` | getal, groter dan 0 en hoogstens 1 | `0.3` | C | Hoe snel de geleerde activiteitsfactoren een nieuwe activiteit volgen: het gewicht van de nieuwste meting in de exponentiële afvlakking (`Update-PSBarActivityFactor`, versie 1.1.0). |

### Mail

`Mail` is een hashtable, verplicht op elke host. Ze wordt gekopieerd naar de
verbruikspunten, maar alleen de centrale host verstuurt mail.

| Sleutel | Type | Standaard | Betekenis |
|---|---|---|---|
| `Mail.DeliveryMethod` | string | `'Smtp'` | `Smtp` verstuurt via de server. `PickupDirectory` schrijft elke mail als `.eml`-bestand, zonder te versturen: voor tests en demo's. |
| `Mail.SmtpServer` | string | verplicht bij `Smtp` | Naam of adres van de SMTP-server. |
| `Mail.Port` | int 1–65535 | verplicht bij `Smtp` | 25 zonder TLS, 587 met STARTTLS. |
| `Mail.UseSsl` | bool | `$false` | Verbinding versleutelen met STARTTLS. |
| `Mail.From` | string | verplicht | Afzender, één mailadres. |
| `Mail.To` | string | geen (optioneel) | Verantwoordelijke voor bestellingen: ontvangt het bestelvoorstel en het dagrapport. |
| `Mail.CredentialName` | string | geen (optioneel) | Naam van een credential opgeslagen met `Save-PSBarCredential`, voor een server met aanmelding. Zonder: mail zonder aanmelding. |
| `Mail.PickupDirectory` | string | verplicht bij `PickupDirectory` | Map voor de `.eml`-bestanden. |

## Voorbeeld: centrale host

```powershell
@{
    HostRole                  = 'Central'
    LocationName              = ''
    LocationId                = ''
    DataPath                  = '%ProgramData%\PSBar\data'
    LogPath                   = '%ProgramData%\PSBar\logs'
    LogLevel                  = 'Info'
    EventLogSource            = 'PSBar'
    ThrottleLimit             = 5
    ClockSkewThresholdSeconds = 120
    Categories                = @('Bier', 'Wijn', 'Frisdrank', 'Water', 'Chips', 'Chocolade')
    Endpoints                 = @(
        @{ HostName = 'PSBAR-CAFE'; LocationName = 'Cafetaria' },
        @{ HostName = 'PSBAR-AFD1'; LocationName = 'Afdelingsbar' }
    )
    Roles                     = @{
        Teller  = @('BAR\PSBar-Tellers')
        Manager = @('BAR\PSBar-Managers')
        Admin   = @('BAR\PSBar-Admins')
    }
    ServiceAccount            = 'BAR\svc-psbar'
    Mail                      = @{
        DeliveryMethod  = 'PickupDirectory'
        From            = 'psbar@bar.lab'
        To              = 'bestellingen@bar.lab'
        PickupDirectory = '%ProgramData%\PSBar\mail'
    }
}
```

De optionele sleutels ontbreken hier en krijgen hun standaardwaarde.

## Enkelvoudige waarden wijzigen

`Set-PSBarConfig` wijzigt `LogLevel`, `ThrottleLimit`,
`ClockSkewThresholdSeconds`, `DataPath` en `LogPath`. Het valideert eerst,
bewaart het oude bestand als `.bak` en laadt de configuratie opnieuw:

```powershell
Set-PSBarConfig -LogLevel Debug -WhatIf
```

`Endpoints`, `Roles` en de andere sleutels wijzig je bewust met de hand: een
verbruikspunt toevoegen of een rol aan een andere groep geven heeft een
grotere impact. Commentaar in het bestand blijft niet bewaard bij
`Set-PSBarConfig`.
