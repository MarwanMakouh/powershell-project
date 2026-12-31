# Architectuur

## Overzicht

PSBar beheert een verspreide omgeving: één centrale host en meerdere
verbruikspunten, elk op een eigen Windows-server in hetzelfde AD-domein.
Elk verbruikspunt heeft een eigen SQLite-database en blijft werken als het
netwerk of de centrale host wegvalt. De centrale host verzamelt de gegevens,
beheert de catalogus en stuurt alles aan.

**Alle verbindingen gaan uit van de centrale host,** met PowerShell Remoting
over WinRM (Microsoft, z.d.-b, z.d.-o). Een verbruikspunt opent zelf nooit
een verbinding: het heeft geen credentials voor andere hosts
nodig, en de centrale host bepaalt wanneer er gesynchroniseerd wordt.

## Componenten

| Component | Waar | Rol |
|---|---|---|
| Module `PSBar` | elke host, in `Program Files\WindowsPowerShell\Modules\PSBar\<versie>` | alle logica; publieke cmdlets in `Public/`, hulpfuncties in `Private/` |
| PSSQLite 1.1.0 | meegeleverd in `PSBar/vendor`, op elke host geïnstalleerd | toegang tot SQLite vanuit Windows PowerShell 5.1 |
| Configuratie | `C:\ProgramData\PSBar\PSBar.config.psd1` | rol van de host, paden, verbruikspunten, AD-groepen, mail |
| Database | `C:\ProgramData\PSBar\data\psbar.db` | centraal: catalogus en alle gesynchroniseerde gegevens; verbruikspunt: catalogus en eigen tellingen en leveringen |
| Geplande taken | Task Scheduler, map `\PSBar\` | `DailyRun` (centraal) en `Maintenance` (elke host) |
| Taakscript | `C:\ProgramData\PSBar\bin\Invoke-PSBarTask.ps1` | start het juiste PSBar-commando en geeft de exitcode door |
| Logging | `C:\ProgramData\PSBar\logs` en het Application-eventlog | een logbestand per dag; waarschuwingen en fouten ook in het eventlog |
| Runbestanden | `C:\ProgramData\PSBar\runs` | resultaat van de laatste run en het laatste onderhoud als JSON |
| AD-groepen | domeincontroller | geven de PSBar-rollen |

```mermaid
flowchart LR
    subgraph AD["Active Directory (DC01)"]
        G["Groepen<br/>PSBar-Tellers / -Managers / -Admins"]
        S["svc-psbar of gMSA gmsa-psbar$"]
    end
    subgraph C["PSBAR-CENTRAL"]
        CM["Module PSBar"]
        CD[("Centrale database")]
        T1["Taak DailyRun<br/>(ServiceAccount)"]
        T2["Taak Maintenance<br/>(SYSTEM)"]
    end
    subgraph E1["PSBAR-CAFE"]
        EM1["Module PSBar"]
        ED1[("Lokale database")]
        ET1["Taak Maintenance"]
    end
    subgraph E2["PSBAR-AFD1"]
        EM2["Module PSBar"]
        ED2[("Lokale database")]
        ET2["Taak Maintenance"]
    end
    CM -- "PowerShell Remoting<br/>(WinRM, Kerberos)" --> EM1
    CM -- "PowerShell Remoting" --> EM2
    CM --- CD
    EM1 --- ED1
    EM2 --- ED2
    T1 --> CM
    G -.->|rollen via Windows-token| CM
    G -.-> EM1
    G -.-> EM2
```

### Waarom deze keuzes

- **SQLite per verbruikspunt.** Een bar moet kunnen tellen en leveringen
  registreren zonder netwerk. Een lokale database in één bestand vraagt geen
  databaseserver en geen beheer op het verbruikspunt.
- **PSSQLite meegeleverd.** Windows PowerShell 5.1 heeft geen SQLite aan
  boord. PSSQLite (Frame, z.d.) verpakt de ADO.NET-provider
  System.Data.SQLite (System.Data.SQLite, z.d.) in cmdlets. Door de module
  mee te leveren werkt de uitrol zonder internet op de verbruikspunten.
- **Windows PowerShell 5.1.** Remoting naar de servers draait in 5.1, dus
  alle code moet daar werken. De tests draaien op 5.1 en op PowerShell 7.
- **Trekken in plaats van duwen.** De centrale host haalt de gegevens op.
  Daardoor hoeft een verbruikspunt de centrale host niet te kennen, en is er
  één plaats die de volgorde en het tempo bepaalt (`ThrottleLimit`).
- **GUID's als sleutel en UTC als tijd.** Elk verbruikspunt maakt rijen aan
  zonder overleg met de anderen. Een GUID is overal uniek, en UTC-tijden in
  ISO 8601 (de round-trip-notatie `o` van .NET; Microsoft, z.d.-ak) zijn
  vergelijkbaar tussen hosts, ongeacht tijdzone of zomeruur.
- **Conventies van PowerShell voor de cmdlets.** Ze gebruiken goedgekeurde
  werkwoorden (Microsoft, z.d.-e), hebben help in het commentaar (Microsoft,
  z.d.-a), en ondersteunen `-WhatIf` als ze iets wijzigen (Microsoft,
  z.d.-i).

## De twee gegevensstromen

```mermaid
flowchart LR
    subgraph Centraal["Centrale host"]
        CAT["Catalogus<br/>Location, Supplier, Product"]
        DATA["Gesynchroniseerde gegevens<br/>StockCount, Delivery"]
        OUT["Verbruik, bestelvoorstel,<br/>dagrapport"]
    end
    subgraph VP["Verbruikspunt"]
        LCAT["Kopie van de catalogus"]
        LDATA["Eigen tellingen en leveringen<br/>(SyncedUtc leeg = open)"]
    end
    CAT -- "stroom 1: catalogus<br/>Get-PSBarCatalog → Import-PSBarCatalog" --> LCAT
    LDATA -- "stroom 2: tellingen en leveringen<br/>Export-PSBarPendingData → Merge-PSBarPendingData" --> DATA
    DATA --> OUT
```

**1. De catalogus: centraal → verbruikspunt.** Leveranciers en producten
worden alleen centraal beheerd. `Get-PSBarCatalog` maakt per verbruikspunt
één object met de eigen `Location`-rij, alle leveranciers en alle producten,
ook de inactieve, zodat het verbruikspunt leert dat een product niet meer
gebruikt wordt. `Import-PSBarCatalog` schrijft het in één transactie: een rij
wordt toegevoegd of ter plaatse bijgewerkt, nooit verwijderd. De korte
schrijfwijze daarvoor, `INSERT ... ON CONFLICT DO UPDATE` (upsert), bestaat
pas sinds SQLite 3.24 (SQLite, z.d.-g); onder Windows PowerShell 5.1 laadt
PSSQLite een oudere SQLite, dus doet PSBar een `SELECT` gevolgd door een
`INSERT` of `UPDATE`. `INSERT OR REPLACE` kan niet: dat verwijdert de rij
eerst (SQLite, z.d.-e), wat de vreemde sleutels weigeren. Zo blijven
oude tellingen naar hun product verwijzen. `Install-PSBar` en
`Sync-PSBarData` sturen de catalogus automatisch.

Sinds versie 1.1.0 bevat de catalogus ook de activiteitstypes, en de
activiteiten van dat verbruikspunt en die voor alle locaties. Een
verbruikspunt kent alleen zijn eigen `Location`-rij, dus een activiteit van
een andere locatie zou de vreemde sleutel breken. Activiteiten zijn de enige
uitzondering op "nooit verwijderen": een activiteit die centraal verwijderd
werd, staat niet meer in de catalogus en wordt ook op het verbruikspunt
verwijderd. Dat is veilig, want niets verwijst naar een activiteit.

**2. De tellingen en leveringen: verbruikspunt → centraal.** Een
barmedewerker bewaart een telling of levering lokaal met een lege
`SyncedUtc`. `Sync-PSBarData` haalt de open rijen op, bewaart ze centraal en
laat het verbruikspunt ze daarna als gesynchroniseerd markeren. Uit die
gegevens berekent de centrale host het verbruik en het bestelvoorstel.

## Het synchronisatieverloop

`Sync-PSBarData` draait op de centrale host. Het opent per verbruikspunt één
sessie (parallel, tot `ThrottleLimit`), stuurt de catalogus en doorloopt dan
voor elk verbruikspunt vier stappen:

```mermaid
sequenceDiagram
    autonumber
    participant C as Centrale host<br/>Sync-PSBarData
    participant CD as Centrale database
    participant V as Verbruikspunt
    participant VD as Lokale database

    C->>CD: SyncLog-rij met status Running
    C->>V: Export-PSBarPendingData
    V->>VD: SELECT ... WHERE SyncedUtc IS NULL
    VD-->>V: open tellingen en leveringen
    V-->>C: open rijen (max. SyncBatchSize) en UTC-tijd
    C->>CD: Merge-PSBarPendingData<br/>één transactie, INSERT OR IGNORE
    CD-->>C: geaccepteerde Id's, geweigerde rijen
    C->>V: Complete-PSBarSync -CountId ... -DeliveryId ...
    V->>VD: UPDATE SyncedUtc = nu<br/>één transactie, alleen open rijen
    V-->>C: aantal gemarkeerde rijen
    C->>CD: SyncLog-rij: eindstatus, aantallen, klokverschil
```

| Stap | Wat | Waar |
|---|---|---|
| 1. Ophalen | `Export-PSBarPendingData` leest de open rijen, oudste eerst, tot `SyncBatchSize`. Het wijzigt niets. | verbruikspunt |
| 2. Centraal bewaren | `Merge-PSBarPendingData` controleert elke rij (bestaat het product, de locatie, is de hoeveelheid geldig) en schrijft de geldige rijen in **één transactie**. | centrale host |
| 3. Bevestigen | `Complete-PSBarSync` zet `SyncedUtc` voor precies de geaccepteerde Id's, in **één transactie**. | verbruikspunt |
| 4. Loggen | De `SyncLog`-rij krijgt de eindstatus, de aantallen en het klokverschil. | centrale host |

Heeft een verbruikspunt meer dan `SyncBatchSize` rijen, dan volgen stap 1 tot
3 opnieuw, tot 20 rondes per synchronisatie. Het ophalen gebeurt bij alle
verbruikspunten tegelijk; het centraal bewaren één na één, omdat SQLite één
schrijver tegelijk toelaat (SQLite, z.d.-c). PSBar begint elke schrijvende
transactie met `BEGIN IMMEDIATE` en zet `busy_timeout`, zodat een tweede
schrijver wacht in plaats van halverwege te falen.

### Waarom het een crash overleeft

De regel is: **een verbruikspunt markeert een rij pas als gesynchroniseerd
nadat de centrale host bevestigd heeft dat ze bewaard is.** En de centrale
host herkent een rij die ze al heeft aan haar GUID: `INSERT OR IGNORE` slaat
een rij met een bestaande primaire sleutel over (SQLite, z.d.-e). Wat er ook
misloopt, een rij gaat nooit verloren en komt nooit dubbel binnen:

| Crash of verbinding weg | Toestand | Wat er bij de volgende synchronisatie gebeurt |
|---|---|---|
| tijdens stap 1 | niets gewijzigd | alles opnieuw |
| tijdens stap 2 | de transactie wordt teruggedraaid: centraal niets bewaard | de rijen zijn nog open en komen opnieuw |
| tussen stap 2 en 3 | centraal bewaard, lokaal nog open (status `PendingConfirmation`) | de rijen komen opnieuw; `INSERT OR IGNORE` slaat ze over, en ze worden alsnog bevestigd |
| tijdens stap 3 | de transactie op het verbruikspunt: alle rijen gemarkeerd of geen | geen of alle rijen komen opnieuw; beide gevallen zijn veilig |
| tijdens stap 4 | de `SyncLog`-rij blijft `Running` | zichtbaar in `Get-PSBarSyncLog`: de centrale host stopte halverwege |

Twee keer dezelfde synchronisatie uitvoeren geeft dus hetzelfde resultaat als
één keer: de bewerking is idempotent. Een geweigerde rij (bijvoorbeeld een
telling met een product dat centraal niet bestaat) wordt niet bevestigd,
blijft open op het verbruikspunt en komt terug zodra de oorzaak weg is.

De tijden in de gegevens worden nooit aangepast. Een klokverschil boven
`ClockSkewThresholdSeconds` geeft alleen een waarschuwing. De standaard staat
op 120 seconden, ruim onder de 5 minuten waarboven Kerberos een aanmelding
weigert (Microsoft, z.d.-u), want een
"gecorrigeerde" tijd zou de volgorde van tellingen en leveringen kunnen
vervalsen.

## Het databaseschema

Elke host heeft hetzelfde schema, ook al worden sommige tabellen maar op één
soort host gevuld. Eén schema houdt de migraties, de tests en de
synchronisatie eenvoudig.

```mermaid
erDiagram
    Location ||--o{ StockCount : "telt"
    Location ||--o{ Delivery : "ontvangt"
    Location ||--o{ SyncLog : "wordt gesynchroniseerd"
    Supplier |o--o{ Product : "levert"
    Product ||--o{ StockCountLine : "geteld in"
    Product ||--o{ Delivery : "geleverd in"
    StockCount ||--|{ StockCountLine : "bevat"
    ActivityType ||--o{ Activity : "soort van"
    ActivityType ||--o{ ActivityFactor : "geleerd voor"
    Location |o--o{ Activity : "op, of overal als leeg"

    Location {
        TEXT Id PK
        TEXT Name UK
        TEXT HostName UK
        INTEGER Active
    }
    Supplier {
        TEXT Id PK
        TEXT Name UK
        TEXT Email
        INTEGER LeadTimeDays
        INTEGER ReviewDays
    }
    Product {
        TEXT Id PK
        TEXT Name UK
        TEXT Category
        TEXT SupplierId FK
        INTEGER PackSize
        INTEGER MinStock
        INTEGER Active
        TEXT UpdatedUtc
    }
    StockCount {
        TEXT Id PK
        TEXT LocationId FK
        TEXT CountedUtc
        TEXT CountedBy
        TEXT SyncedUtc
    }
    StockCountLine {
        TEXT CountId PK
        TEXT ProductId PK
        INTEGER Quantity
    }
    Delivery {
        TEXT Id PK
        TEXT LocationId FK
        TEXT ProductId FK
        INTEGER Quantity
        TEXT DeliveredUtc
        TEXT RegisteredBy
        TEXT SyncedUtc
    }
    SyncLog {
        TEXT Id PK
        TEXT LocationId FK
        TEXT StartedUtc
        TEXT EndedUtc
        TEXT Status
        INTEGER CountsPulled
        INTEGER DeliveriesPulled
        INTEGER RowsRejected
        INTEGER ClockSkewSec
        TEXT Message
    }
    ActivityType {
        TEXT Id PK
        TEXT Name UK
        REAL DefaultFactor
    }
    Activity {
        TEXT Id PK
        TEXT ActivityTypeId FK
        TEXT LocationId FK
        TEXT Name
        TEXT StartUtc
        TEXT EndUtc
        TEXT Notes
        TEXT FactorProcessedUtc
    }
    ActivityFactor {
        TEXT ActivityTypeId PK
        TEXT Category PK
        REAL Factor
        INTEGER SampleCount
        TEXT UpdatedUtc
    }
```

| Tabel | Gevuld op | Inhoud |
|---|---|---|
| `Location` | beide | de verbruikspunten; een verbruikspunt kent alleen zijn eigen rij |
| `Supplier`, `Product` | centraal beheerd, gekopieerd naar elk verbruikspunt | de catalogus |
| `StockCount`, `StockCountLine` | verbruikspunt, daarna centraal | een telling met één regel per product |
| `Delivery` | verbruikspunt, daarna centraal | een levering van één product |
| `SyncLog` | centraal | één rij per synchronisatie met een verbruikspunt |
| `ActivityType`, `Activity` | centraal beheerd, de relevante rijen gekopieerd naar elk verbruikspunt | de activiteitenkalender (versie 1.1.0) |
| `ActivityFactor` | centraal | de geleerde factor per activiteitstype en productcategorie |
| `SchemaVersion` | beide | de toegepaste migraties |

Afspraken:

- **Sleutels** zijn GUID's als `TEXT`. **Tijden** zijn ISO 8601 in UTC als
  `TEXT`, bijvoorbeeld `2026-11-27T10:15:30Z`. Zo sorteert een tekstvergelijking
  ook in de tijd.
- **`SyncedUtc`** is op een verbruikspunt leeg tot de centrale host de rij
  bevestigd heeft. Centraal is het het moment van aankomst.
- **Partiële indexen** op `StockCount` en `Delivery` bevatten alleen de rijen
  met een lege `SyncedUtc`: precies wat de synchronisatie zoekt (SQLite,
  z.d.-f). Ze blijven klein, hoe lang de geschiedenis ook wordt.
- **Unieke indexen met `COLLATE NOCASE`** op `Product.Name` en
  `Location.HostName`: `Leffe Blond` en `leffe blond` zijn hetzelfde product.
- **Vreemde sleutels** beschermen de geschiedenis: een product met tellingen
  kan niet verwijderd worden, alleen inactief gezet.

Het schema groeit met migraties in `PSBar/Data/schema` (`001_initial.sql` tot
`006_activity_processed.sql`). `Update-PSBarSchema` past elke ontbrekende migratie
toe in één transactie, samen met haar rij in `SchemaVersion`. SQLite kan een
`CHECK`-voorwaarde niet wijzigen; migratie 004 bouwt de tabel daarom opnieuw
op volgens de werkwijze uit de SQLite-documentatie (SQLite, z.d.-a). Een mislukte
migratie laat de database zoals ze was. `Initialize-PSBarDatabase` is daardoor
veilig om opnieuw uit te voeren.

## Activiteiten: leren en voorspellen

Versie 1.1.0 voegt een activiteitenkalender toe. Een activiteit heeft een
type, een begin, een einde en een locatie (of alle locaties). Het
bestelvoorstel gebruikt ze om vooruit te kijken.

```mermaid
flowchart LR
    K["Kalender<br/>New-PSBarActivity, Import-PSBarActivity (.ics)"] --> A[("Activity")]
    T[("Tellingen en leveringen")] --> C["Get-PSBarConsumption -Detailed<br/>intervallen per product"]
    A --> U["Update-PSBarActivityFactor<br/>meten en afvlakken"]
    C --> U
    U --> F[("ActivityFactor<br/>per type en categorie")]
    A --> V["Get-PSBarForecast<br/>verbruik per dag x factor"]
    F --> V
    C --> V
    V --> B["Get-PSBarOrderProposal<br/>Reason Activity"]
```

**Meten.** Na een activiteit telt de centrale host per productcategorie het
verbruik op per interval tussen twee tellingen. Een interval dat de
activiteit voor minstens de helft overlapt, is een activiteitsinterval; een
interval dat geen enkele activiteit raakt, is gewoon. De gemeten factor is het
gemiddelde verbruik per dag in de activiteitsintervallen gedeeld door dat in
de gewone intervallen. Minder dan 3 gewone intervallen of geen enkel
activiteitsinterval: geen meting. Dat vraagt tellingen vlak voor en na de
activiteit, zoals het tellen voor en na de shift. Ook een gemeten factor 0
(niets verkocht tijdens de activiteit) is geen meting: de tellingen zijn
hele stuks, dus een categorie met weinig verkoop toont soms toevallig 0, en
de tabel `ActivityFactor` aanvaardt alleen een factor boven 0. De andere
categorieën van dezelfde activiteit worden wel geleerd.

**Afvlakken.** De nieuwe factor is `α x meting + (1 - α) x oude factor`, met
α = `ActivityLearningRate` (standaard 0.3). Zonder oude factor wordt de
meting overgenomen. Zo weegt elke oudere activiteit minder, en stuurt één
uitzonderlijk feest de factor niet helemaal bij. `FactorProcessedUtc` houdt
bij welke activiteiten verwerkt zijn, zodat elke activiteit één keer telt.
De nachtelijke run leert in de stap `Factors`, na de synchronisatie en voor
het bestelvoorstel. Daarna volgt (versie 1.2.0) de stap `Drift`, die elk
verbruikspunt met zijn gewenste toestand vergelijkt.

**Voorspellen.** Per product, locatie en dag van de bestelperiode
(`LeadTimeDays + ReviewDays`): het gemiddelde verbruik maal de factor van de
activiteit op die dag. Bij meerdere activiteiten op één dag telt de hoogste
factor, niet het product van de factoren. Zonder geleerde factor geldt de
`DefaultFactor` van het type. Zonder geplande activiteiten geeft het
bestelvoorstel exact hetzelfde als in versie 1.0.0, omdat de voorspelling dan
niet meegegeven wordt.

De rekenregels zitten in pure functies zonder database
(`Measure-PSBarActivityFactor`, `Update-PSBarSmoothedFactor`,
`Get-PSBarActivityDayFactor`, `Measure-PSBarExpectedConsumption`), zodat ze
met vaste getallen getest worden. Alle SQL werkt op SQLite 3.8.8.3: de
factoren worden geschreven met een `UPDATE` en, als er geen rij was, een
`INSERT`, zonder `ON CONFLICT`.

## Gewenste toestand en drift (versie 1.2.0)

PSBar beschrijft per verbruikspunt hoe het eruit moet zien, en vergelijkt dat
met wat er werkelijk is. Het idee komt van PowerShell DSC
(Microsoft, z.d.-z), maar zonder
Local Configuration Manager: de resources reizen mee met de module en werken
via de remoting die PSBar al gebruikt (zie keuze 15 in [design.md](design.md)).

**De gewenste toestand** (`Get-PSBarDesiredState`) komt alleen uit wat de
centrale host weet: de versie in het manifest, de hoogste migratie, de
configuratie die `Install-PSBar` voor die locatie zou schrijven (met haar
SHA256-hash, zonder de commentaarregels met het tijdstip), de onderhoudstaak
en het serviceaccount. Het leest niets op het verbruikspunt.

**De resources** staan elk in een eigen bestand in
`PSBar/Private/DesiredState/Resources`, met hetzelfde contract:

| Deel | Draait op | Doet |
|---|---|---|
| `Name`, `Severity`, `SetRunsOn` | – | naam, `Critical` of `Warning`, en waar Set draait |
| `Get` | verbruikspunt | leest de werkelijke toestand, verandert niets |
| `Test` | centrale host | vergelijkt gewenst en werkelijk: `$true` of `$false` |
| `Set` | verbruikspunt, of centraal bij `SetRunsOn = 'Central'` | herstelt |
| `Report` | centrale host | twee korte teksten voor het rapport: verwacht en gevonden |

| Resource | Ernst | Wat |
|---|---|---|
| ModuleVersion | Critical | de PSBar-versie van de centrale host; Set is `Install-PSBar -Force`, centraal |
| Configuration | Critical | het configuratiebestand, vergeleken via de hash |
| SchemaVersion | Critical | de hoogste migratie in de database |
| ServiceAccountAccess | Critical | lid van Remote Management Users en Modify op de datamap |
| MaintenanceTask | Warning | de onderhoudstaak bestaat, staat aan en start op het juiste uur |
| EventLogSource | Warning | de Event Log-bron bestaat |

```mermaid
flowchart LR
    G["Get-PSBarDesiredState<br/>per verbruikspunt"] --> D["Get-PSBarDrift"]
    R["Resources<br/>Get, Test, Set, Report"] --> D
    D -->|"Invoke-Command, parallel:<br/>Get als tekst"| H["Verbruikspunt<br/>werkelijke toestand"]
    H -->|"XML-tekst"| D
    D -->|"Test en Report<br/>centraal"| O["PSBar.Drift"]
    O --> T["Test-PSBarConfiguration"]
    O --> E["Test-PSBarEndpoint<br/>DriftCount"]
    O --> N["Nachtelijke run<br/>stap Drift, dagrapport"]
    O --> P["Repair-PSBarEndpoint<br/>Set in vaste volgorde"]
```

**Get-PSBarDrift** is de motor. Eén `Invoke-Command` voor alle hosts, tot
`ThrottleLimit` tegelijk, voert op elke host de Get van elke resource uit.
De resources en de gewenste toestanden gaan als één XML-tekst mee
(`PSSerializer`), en elke werkelijke toestand komt zo terug: remoting zou
diepere lagen anders als tekst doorgeven. Test en Report draaien daarna op de
centrale host. Een host die niet antwoordt, geeft `Reachable = $false` en
geen fout. Een Get die iets niet mag lezen, geeft een eigenschap `Unknown`
met de reden: dan is de resource niet gecontroleerd, maar ook geen drift.
Dat gebeurt in de nachtelijke run: het serviceaccount is geen beheerder en
ziet de onderhoudstaak van SYSTEM niet.

**Repair-PSBarEndpoint** voert de Set uit van elke resource die afwijkt, in
deze vaste volgorde: ModuleVersion, Configuration, SchemaVersion,
EventLogSource, ServiceAccountAccess, MaintenanceTask. ModuleVersion eerst,
omdat de andere Sets de module op het verbruikspunt gebruiken en
SchemaVersion de nieuwe migratiebestanden nodig heeft; Configuration voor
MaintenanceTask, omdat het uur van de taak uit de configuratie komt. Een Set
die faalt, houdt de rest niet tegen. Daarna wordt opnieuw getest, en elke
afwijking krijgt `Repaired`, `NotRepaired`, `Failed` of `Unreachable`. Een
host zonder drift wordt niet aangeraakt.

### De lijst van verbruikspunten

Elke cmdlet die de verbruikspunten nodig heeft, vraagt ze aan
`Get-PSBarEndpointList`. `EndpointSource` in de configuratie kiest de bron:

- `Config` (standaard): `Endpoints` in het configuratiebestand, zoals voordien.
- `ADGroup`: de computers in de AD-groep `EndpointGroup`, ook via geneste
  groepen. De beschrijving van het computerobject wordt de `LocationName`;
  een lege beschrijving geeft de computernaam.

AD wordt doorzocht met `[adsisearcher]`, een `DirectorySearcher`
(Microsoft, z.d.-h), in één kleine functie
`Find-PSBarDirectoryEntry`, zodat de centrale host geen RSAT nodig heeft en de
tests de zoekopdracht kunnen mocken. Geneste groepen tellen mee via de regel
`1.2.840.113556.1.4.1941` (Microsoft, z.d.-af). Elke waarde in
de LDAP-filter wordt geëscapet volgens RFC 4515 (Smith, 2006). Zie keuze 16 in
[design.md](design.md).

## Het dashboard (versie 1.4.0)

`Show-PSBarDashboard` is een WinForms-venster bovenop de publieke cmdlets.
Het heeft **geen eigen logica**: elke knop roept dezelfde cmdlet aan als de
console, met dezelfde rolcontrole. De keuze voor WinForms staat in
[design.md](design.md#18-het-dashboard-versie-140); de vernieuwing van
versie 1.5.0 (zijbalk, kerncijfers, hostlijst, skeleton loading, zoekveld en
Nieuw product) in [design.md](design.md#20-het-dashboard-in-versie-150).

### Lagen

```mermaid
flowchart TB
    S["Show-PSBarDashboard<br/>(STA, rollen, tabbladen)"] --> F["New-PSBarDashboardForm<br/>(venster en statusbalk)"]
    S --> R["Open-PSBarUiRunspacePool<br/>(achtergrondrunspaces, laden de module<br/>terwijl het venster opbouwt)"]
    F --> H["New-PSBarUiSidebar, New-PSBarUiTopBar<br/>(zijbalk, bovenbalk, zoekveld)"]
    F --> T1["New-PSBarCountTab"]
    F --> T2["New-PSBarStockTab"]
    F --> T3["New-PSBarOrderTab"]
    F --> T4["New-PSBarStatusTab"]
    T1 & T2 & T3 & T4 --> P["Pure functies<br/>(met unittests)"]
    T1 & T2 & T3 & T4 --> B["Invoke-PSBarUiBackground<br/>(runspace uit de pool)"]
    B --> R
    T1 & T2 & T3 & T4 --> C["Publieke cmdlets<br/>New-PSBarStockCount, Get-PSBarStock,<br/>Get-PSBarOrderProposal, Sync-PSBarData, ..."]
    B --> C
```

| Laag | Bestanden | Wat ze doen |
|---|---|---|
| Ingang | `Public/UI/Show-PSBarDashboard.ps1` | Controleert Windows en geen remote sessie. Start opnieuw met `-STA` als dat nodig is. Leest de configuratie en de rollen, en kiest de tabbladen. Opent de pool met achtergrondrunspaces voor het venster opbouwt, en sluit ze als het venster sluit. |
| Venster | `New-PSBarDashboardForm`, `Show-PSBarUiForm` | Bouwt het venster met de tabbladen en de statusbalk (host, gebruiker, rol, laatste actie), en toont het. |
| Tabbladen | `New-PSBarCountTab`, `New-PSBarStockTab`, `New-PSBarOrderTab`, `New-PSBarStatusTab` | Eén functie per tabblad, met de functies achter de knoppen ernaast (`Save-PSBarCountGrid`, `Export-PSBarUiOrder`, `Invoke-PSBarUiSync`, …). |
| Pure functies | `Get-PSBarDashboardTab`, `ConvertFrom-PSBarCountGrid`, `Get-PSBarStockRowStyle`, `Select-PSBarOrderLine`, `Get-PSBarStatusColor`, `Format-PSBarUiSyncSummary`, `ConvertTo-PSBarUiMessage`, `ConvertTo-PSBarUiLocalTime`; sinds 1.5.0 ook `Get-PSBarCountSummary`, `Get-PSBarStockSummary`, `Get-PSBarOrderSummary`, `Get-PSBarStatusSummary`, `Get-PSBarStatusCard`, `Get-PSBarUiFilterOption`, `Test-PSBarUiSearchMatch`, `ConvertFrom-PSBarProductForm`, `Get-PSBarUiMonogram`, `Get-PSBarUiLatestTime` | Zelfde invoer, zelfde uitvoer, geen neveneffecten. Ze beslissen wat het venster toont, en hebben eigen unittests. |
| Hulp | `Invoke-PSBarUiBackground`, `Complete-PSBarUiBackground`, `Show-PSBarUiError`, `Show-PSBarUiMessage`, `Show-PSBarUiQuestion`, `Set-PSBarUiLastAction` | Achtergrondwerk, foutmeldingen zonder stack trace (en wel in het log), vragen en de statusbalk. |
| Opmaak (versie 1.4.1, vernieuwd in 1.5.0) | `Get-PSBarUiTheme`, `Get-PSBarUiColor`, `New-PSBarUiSidebar`, `New-PSBarUiTopBar`, `New-PSBarUiNavigation`, `Update-PSBarUiNavigation`, `New-PSBarUiSummaryBar`, `Set-PSBarUiSummary`, `New-PSBarUiSegment`, `Select-PSBarUiSegment`, `Set-PSBarUiSegmentOption`, `New-PSBarStatusCardControl`, `Set-PSBarUiButtonStyle`, `Set-PSBarUiGridStyle`, `Set-PSBarUiRowColor` | Eén kleurenschema (indigo) voor het hele dashboard: de zijbalk met een knop per tabblad in plaats van de klassieke tabbladen, de bovenbalk met het zoekveld, de balk met kerncijfers, de filterknoppen, de hostkaarten, platte knoppen en de tabellen. Geen enkele andere functie noemt nog zelf een kleur. Zie [design.md](design.md#19-de-moderne-look-van-het-dashboard-versie-141) en keuze 20. |
| Laden (versie 1.5.0) | `Open-PSBarUiRunspacePool`, `Close-PSBarUiRunspacePool`, `Invoke-PSBarUiTabFirstShow`, `New-PSBarUiSkeleton`, `Set-PSBarUiLoading`, `Write-PSBarUiShimmer` | Het venster verschijnt voor er gegevens gelezen zijn. Een tabblad leest zijn gegevens de eerste keer dat het zichtbaar wordt, in een runspace uit een gedeelde pool die de module al geladen heeft. Tot de gegevens er zijn, staan er grijze balkjes met een glans (skeleton loading). |
| Nieuw product (versie 1.5.0) | `New-PSBarProductPanel`, `Show-PSBarProductPanel`, `Update-PSBarProductPanel`, `Hide-PSBarProductPanel`, `Add-PSBarUiProduct` | Een zijpaneel op Voorraad, centraal en voor een Manager, dat een product toevoegt met `New-PSBarProduct`. De velden worden tijdens het typen gecontroleerd door `ConvertFrom-PSBarProductForm`. |

### Tabbladen per rol en HostRole

| Tabblad | Verbruikspunt | Centrale host |
|---|---|---|
| Tellen | Teller | – |
| Voorraad | Teller | Manager |
| Bestellen | – | Manager |
| Status | – | Admin |

De rollen zijn hiërarchisch: een Admin ziet ook de tabbladen van een Manager.

### Threads: STA, UI-thread en runspace

WinForms heeft een *single-threaded apartment* (STA) nodig. Elk venster
hoort bij de thread die het maakte, en alleen die thread mag het wijzigen.
Die UI-thread verwerkt in een lus de klikken en het hertekenen. Een cmdlet die
lang duurt, mag daar dus niet draaien:

```mermaid
sequenceDiagram
    participant U as UI-thread (venster)
    participant R as Runspace (eigen thread)
    participant T as Timer (op de UI-thread)
    U->>U: knop uit, wachtcursor
    U->>R: BeginInvoke(Sync-PSBarData)
    Note over U: het venster blijft reageren
    loop elke 100 ms
        T->>R: klaar?
    end
    T->>U: Complete-PSBarUiBackground: uitvoer, fout
    U->>U: knop aan, cursor terug, callback toont het resultaat
```

De runspace laadt de PSBar-module uit dezelfde map als het venster. Een event
handler draait pas nadat de functie die hem maakte al klaar is. Daarom zit
alles wat hij nodig heeft in de `Tag` van een control (de toestand van het
tabblad als hashtable), of in de `-Context` van `Invoke-PSBarUiBackground`.

### Snelkoppelingen

| Host | Snelkoppeling | Gemaakt door | Desired state |
|---|---|---|---|
| verbruikspunt | **PSBar Tellen** in het startmenu van alle gebruikers | `Install-PSBar` | resource `StartMenuShortcut` (Warning): `Repair-PSBarEndpoint` zet ze terug |
| centrale host | **PSBar Beheer** | `Initialize-PSBarCentral` | – |

Beide starten
`powershell.exe -NoProfile -WindowStyle Hidden -Command "Show-PSBarDashboard"`.
Windows PowerShell 5.1 start in STA, de module wordt voor alle gebruikers op
naam geladen, en er is geen zichtbaar consolevenster.

## Back-up

De onderhoudstaak maakt elke nacht op elke host een back-up van de database.
Een open SQLite-database kopiëren met `Copy-Item` kan een beschadigde kopie
geven, omdat een transactie halverwege kan zitten (SQLite, z.d.-d). In het
experiment `Compare-BackupMethod.ps1` waren op PowerShell 7 4 van de 20 zulke
kopieën kapot (zie [design.md](design.md#4-back-up)). PSBar
laat SQLite de kopie daarom zelf maken, met de Online Backup API
(`SQLiteConnection.BackupDatabase`; SQLite, z.d.-h). Die kopieert alle pagina's
onder een vergrendeling en werkt op elke SQLite-versie: dezelfde code op
Windows PowerShell 5.1 (SQLite 3.8.8.3) en op PowerShell 7 (SQLite 3.30.1).
`VACUUM INTO` (SQLite, z.d.-i) zou ook een consistente kopie geven, maar bestaat
pas sinds SQLite 3.27 (SQLite, 2019), dus niet op de verbruikspunten. Zie
[design.md](design.md#sqlite-versies-op-51-en-7).

Voor de back-up controleert `PRAGMA integrity_check` de database. Is die
beschadigd, dan maakt de taak geen back-up en ruimt ze geen oude op, zodat
de laatste goede kopieën blijven. `experiments/Compare-BackupMethod.ps1`
vergelijkt de methodes terwijl een tweede proces schrijft.

## Het rechtenmodel

Een actie moet langs vier controles:

```mermaid
flowchart TD
    A["Gebruiker start een PSBar-cmdlet"] --> B{"Windows-rechten nodig?<br/>(taak, maprechten, eventbron)"}
    B -- "ja, geen administrator" --> X1["fout: start als administrator"]
    B -- "nee, of administrator" --> C{"PSBar-rol?<br/>AD-groep uit het Windows-token"}
    C -- "rol ontbreekt" --> X2["fout + waarschuwing in het log"]
    C -- "rol aanwezig" --> D{"Juiste host?<br/>HostRole Central of Endpoint"}
    D -- "nee" --> X3["fout: hoort op de andere soort host"]
    D -- "ja" --> E["NTFS-rechten op database en mappen"]
    E --> F["Actie"]
```

**1. PSBar-rollen via AD-groepen.** `Assert-PSBarPermission` is de eerste
regel van elke publieke cmdlet die een rol vraagt. Het vergelijkt de groepen
in het Windows-token van de gebruiker met `Roles` in de configuratie:

| Rol | Groep (lab) | Mag |
|---|---|---|
| Teller | `PSBar-Tellers` | tellen, leveringen, voorraad en catalogus lezen |
| Manager | `PSBar-Managers` | + catalogus beheren, synchroniseren, bestelvoorstel, status |
| Admin | `PSBar-Admins` | + uitrol, geplande taken, herstel |

De rollen zijn hiërarchisch. Het token werkt ook via remoting: een sessie
met Kerberos draagt de groepen van de gebruiker mee naar het verbruikspunt
(Microsoft, z.d.-p), dus daar gebeurt dezelfde controle. Een geweigerde poging wordt gelogd met
de gebruiker en de actie.

**2. Windows-rechten.** Wat de computer zelf verandert, vraagt
administratorrechten: een geplande taak registreren, maprechten zetten, de
Event Log-bron registreren, de module voor alle gebruikers installeren.
Een PSBar-rol is geen vervanging daarvoor.

**3. De rol van de host.** `Assert-PSBarHostRole` laat bijvoorbeeld
`New-PSBarStockCount` alleen op een verbruikspunt toe en
`Get-PSBarOrderProposal` alleen centraal.

**4. NTFS.** De database en de mappen zijn bestanden; wie schrijft, heeft
schrijfrechten nodig. Sinds versie 1.4.0 geven `Install-PSBar` en
`Initialize-PSBarCentral` daarom de groepen van de drie rollen Modify op de
data- en logmap, en centraal ook op de exportmap (`Grant-PSBarRoleAccess`). Een barmedewerker
slaat een telling op onder zijn eigen account. Zonder die rechten kreeg een
lid van PSBar-Tellers "attempt to write a readonly database": in de labtests
telde tot dan toe altijd een administrator. De resource `RoleGroupAccess`
(Critical) bewaakt die rechten in de gewenste toestand. Modify geeft geen
nieuwe acties: wat iemand mag doen, beslist nog altijd stap 1.

### Het serviceaccount

De nachtelijke run draait als het `ServiceAccount` van de configuratie:
`svc-psbar`, of vanaf versie 1.3.0 de gMSA `gmsa-psbar$`. Beide krijgen
dezelfde, zo klein mogelijke rechten:

| Recht | Waar | Waarom |
|---|---|---|
| lid van `PSBar-Managers` | domein | de rol voor synchroniseren en bestelvoorstellen |
| Modify op data, logs, export en runs | centrale host | de database en de uitvoer schrijven |
| Modify op data en logs | verbruikspunt | `SyncedUtc` zetten en loggen |
| lid van Remote Management Users | verbruikspunt | WinRM gebruiken zonder administrator te zijn (Microsoft, z.d.-c) |
| "Log on as a batch job" | centrale host | een taak met opgeslagen wachtwoord mag anders niet starten (Microsoft, z.d.-r); PSBar zet het recht met `secedit` (Microsoft, z.d.-ag). Ook een taak als gMSA heeft het nodig |

Het is **nergens administrator**. De taak (Microsoft, z.d.-ad) gebruikt een
opgeslagen wachtwoord en geen S4U-aanmelding: een S4U-sessie heeft geen
netwerkcredentials (Microsoft, z.d.-w, z.d.-ah), en dan faalt de remoting
naar de verbruikspunten. De onderhoudstaak draait als SYSTEM, want ze werkt
alleen lokaal.

**Een gMSA (versie 1.3.0).** Bij een group managed service account beheren
de domeincontrollers het wachtwoord en wijzigen ze het automatisch
(Microsoft, z.d.-l); alleen PSBAR-CENTRAL mag het ophalen. Wie wat doet:

| Onderdeel | Wat het doet bij een gMSA |
|---|---|
| `Test-PSBarGmsaAccount` | herkent een gMSA aan de `$` op het einde van de naam |
| `Register-PSBarTask -Type DailyRun` | registreert de taak met een principal (LogonType Password) zonder wachtwoord; negeert `-Credential` met een waarschuwing; geeft het batch-recht en de maprechten op de centrale host |
| `Get-PSBarAccountSid` | zoekt de SID van het account op; de rechtenfuncties gebruiken die, en voegen een gMSA via zijn SID toe aan Remote Management Users |
| `Install-PSBar`, `Initialize-PSBarCentral` | geven de rechten van de tabel hierboven, voor een gMSA op dezelfde manier |
| `Test-PSBarEndpoint -IncludeCentral` | controleert met `Test-ADServiceAccount` (`Test-PSBarGmsaPasswordAccess`) of de centrale host het wachtwoord kan ophalen; zo niet, een `Warning` met `ServiceAccount:` |
| `Set-PSBarConfig -ServiceAccount` | schakelt om tussen `svc-psbar` en de gMSA, zonder de andere sleutels te wijzigen |

```mermaid
sequenceDiagram
    participant TS as Task Scheduler (PSBAR-CENTRAL)
    participant DC as DC01
    participant E as Verbruikspunt
    TS->>DC: wachtwoord van gmsa-psbar$ ophalen (computeraccount PSBAR-CENTRAL$)
    DC-->>TS: huidig wachtwoord
    TS->>TS: aanmelden als gmsa-psbar$ (batch)
    TS->>E: PowerShell Remoting (Kerberos, als gmsa-psbar$)
```

Een credential van `Save-PSBarCredential` kan een gMSA niet hebben: zonder
wachtwoord start niemand een PowerShell-venster als de gMSA om ze op te slaan.
Zie [installatie.md](installatie.md#overschakelen-naar-een-gmsa-versie-130).

### Geheimen

Er staat nergens een wachtwoord in code of configuratie. Wachtwoorden worden
gevraagd met `Get-Credential`. Het enige dat PSBar bewaart, is een
credential voor de SMTP-server, met `Export-Clixml` (Microsoft, z.d.-j):
Windows versleutelt het wachtwoord met DPAPI, met een sleutel van de
gebruiker op die computer (Microsoft, z.d.-y). Alleen
het serviceaccount op de centrale host kan het lezen. De map `secrets` is
bovendien afgeschermd tot SYSTEM, Administrators en het serviceaccount.

De map `bin` met het taakscript laat alleen SYSTEM en Administrators
schrijven, want de onderhoudstaak voert dat script uit als SYSTEM: wie het
script kan wijzigen, zou anders SYSTEM-rechten krijgen.

### Remoting en het double-hop-probleem

De centrale host maakt de verbindingen zelf, met Kerberos. Er is geen
tweede sprong: een verbruikspunt hoeft vanuit een sessie nooit verder naar
een andere host. CredSSP of delegatie, de gebruikelijke oplossingen voor het
double-hop-probleem (Microsoft, z.d.-s), is daarom niet nodig.

Vanaf de Hyper-V-host gebruiken de labscripts PowerShell Direct
(Microsoft, z.d.-t): dat werkt via de VMBus, zonder netwerk en zonder
WinRM-configuratie, zodat de VM's al te beheren zijn voor ze in het domein
zitten.

## Bronnen

Alle bronnen staan in [bronnen.md](bronnen.md).
