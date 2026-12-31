# Changelog

Alle belangrijke wijzigingen per versie. De opbouw volgt
[Keep a Changelog](https://keepachangelog.com/nl/1.1.0/), de versienummers
[Semantic Versioning](https://semver.org/lang/nl/). Elke versie is een tag op
`main`.

## [1.5.2] - 2026-12-31

Afronding: alleen documentatie en het versienummer. De code van de module is
niet veranderd.

### Docs

- De analyse is uitgeschreven (`docs/analyse.md`).
- Het gebruik van AI is gedocumenteerd (`docs/ai-gebruik.md`).
- Fase 11 (HTML-rapport) is geschrapt en staat in de roadmap onder "Bewust
  niet gedaan".
- De probleemoplossing is aangevuld met de echte oorzaken van de problemen 4,
  5 en 14.
- Het versienummer is rechtgezet: de tag `v1.5.1` werd gemaakt terwijl
  `PSBar.psd1` nog op 1.5.0 stond. Het manifest gaat daarom van 1.5.0 naar
  1.5.2.

## [1.5.1] - 2026-12-16

### Gewijzigd
- Tests opgeruimd: van 1139 naar 807 tests, met dezelfde coverage. Een
  controle die voor elke publieke functie, elk script, elke resource of elk
  kleurenpaar herhaald werd, is nu één test die alle namen controleert en bij
  een fout de namen noemt die de regel breken (`Module.Tests.ps1`,
  `Scripts.Tests.ps1`, `DesiredState.Tests.ps1`, `DashboardTheme.Tests.ps1`,
  `Config.Tests.ps1`). Weg zijn de tests die iets nog eens controleerden: de
  goedgekeurde werkwoorden (doet PSScriptAnalyzer in de CI), de export van de
  activiteitencmdlets (doet `Module.Tests.ps1`), de standaardfactor van een
  activiteitstype (doen de integratietests), het voorbeeld van de configuratie
  (doet `Get-PSBarConfig`) en het aantal demoproducten per categorie.

## [1.5.0] - 2026-12-16

Fase 10c: het dashboard met een zijbalk, kerncijfers, een hostlijst,
skeleton loading, een zoekveld en een knop voor een nieuw product. Gekozen
uit ontwerpen als afbeelding, vóór er code werd geschreven.

### Toegevoegd

- Een witte zijbalk met een knop per tabblad (met de eerste letter in een
  vierkantje) en onderaan de gebruiker met zijn initialen, en een bovenbalk
  met de titel van het tabblad en waar je bent.
- Per tabblad een balk met vier kerncijfers, berekend door pure functies
  (`Get-PSBarCountSummary`, `Get-PSBarStockSummary`,
  `Get-PSBarOrderSummary`, `Get-PSBarStatusSummary`). Op Tellen volgen
  Ingevuld en Fout het typen.
- Filterknoppen: een knop per categorie op Tellen, Alles en Onder minimum
  en een knop per locatie op Voorraad, Alle en Problemen op Status.
- Een zoekveld in de bovenbalk dat Tellen, Voorraad en Bestellen filtert op
  de productnaam; elk tabblad onthoudt zijn eigen zoektekst. Exporteren en
  mailen nemen alleen wat zichtbaar is.
- Op Voorraad, centraal en voor een Manager, de knop + Nieuw product: een
  zijpaneel dat elk veld tijdens het typen controleert
  (`ConvertFrom-PSBarProductForm`) en het product toevoegt met
  `New-PSBarProduct`.
- Skeleton loading: grijze balkjes met een glans in de vorm van de tabel,
  de hostkaarten en de cijfers, zolang de gegevens laden.

### Gewijzigd

- Het venster verschijnt meteen. Tellen en Voorraad lezen hun gegevens in
  de achtergrond, en elk tabblad leest pas de eerste keer dat het zichtbaar
  wordt.
- Achtergrondwerk gebruikt een gedeelde pool van runspaces die de module
  één keer laadt, terwijl het venster opbouwt
  (`Open-PSBarUiRunspacePool`), in plaats van een nieuwe runspace per
  actie.
- Status toont een kaart per host in plaats van een gekleurde tabel, met de
  problemen bovenaan en de melding in rood of oranje.
- Indigo als accentkleur; de donkere titelbalk en de knoppenrij bovenaan
  van 1.4.1 zijn weg.
- Het optionele HTML-rapport schuift op naar versie 1.6.0.

## [1.4.1] - 2026-12-15

Fase 10b: een moderne look voor het dashboard. Alleen de opmaak verandert;
de knoppen doen hetzelfde als in 1.4.0.

### Gewijzigd

- Eén kleurenschema voor het hele dashboard (`Get-PSBarUiTheme`,
  `Get-PSBarUiColor`). Een unittest controleert het contrast van elke tekst
  met de formule van WCAG 2.1 (minstens 4,5).
- Een donkere titelbalk met PSBar, de host, de gebruiker en de rol.
- Een rij navigatieknoppen in plaats van de klassieke tabbladen; de knop van
  het zichtbare tabblad is blauw. `Ctrl+Tab` werkt nog.
- Platte knoppen: de hoofdactie van elk tabblad blauw, de rest wit, en grijs
  zolang een knop niet kan.
- Tabellen zonder kader, met lichtere koppen en zachtere rijkleuren (groen,
  oranje, rood en grijs), ook in het venster Drift.
- Platte keuzelijsten, grijze hulpteksten en een vlakke statusbalk.
- `Get-PSBarStatusColor` geeft nu de naam van een kleur van het schema
  (`Success`, `Warning`, `Danger`) in plaats van een .NET-kleurnaam.

## [1.4.0] - 2026-12-14

Fase 10, dashboard: een WinForms-venster bovenop de cmdlets, zonder eigen
logica, voor wie niet met de console werkt.

### Toegevoegd

- `Show-PSBarDashboard`: een venster met tabbladen per rol en HostRole.
  - Tellen en Voorraad op een verbruikspunt voor de Teller.
  - Voorraad en Bestellen op de centrale host voor de Manager, en Status
    voor de Admin.
  - Een statusbalk met host, gebruiker, rol en laatste actie.
  - Start zichzelf opnieuw met `-STA` als dat nodig is, en weigert in een
    remote sessie.
  - Fouten verschijnen als begrijpelijke melding zonder stack trace, en
    staan in het log.
- Tabblad Tellen:
  - alle actieve producten per categorie, met de vorige telling;
  - controle tijdens het typen: een ongeldige cel wordt rood, met de reden
    als tooltip, en Opslaan gaat uit;
  - Opslaan via `New-PSBarStockCount`;
  - een venster om een levering te registreren;
  - groot lettertype en ruime rijen.
- Tabblad Voorraad: rood onder het minimum, grijs nooit geteld, filter Enkel
  onder minimum, en centraal een keuzelijst voor de locatie.
- Tabblad Bestellen:
  - het bestelvoorstel, opgehaald in de achtergrond;
  - filters op leverancier en locatie;
  - de kolom Activiteiten;
  - export naar Excel in een gekozen map;
  - mail naar de verantwoordelijke na bevestiging.
- Tabblad Status:
  - `Test-PSBarEndpoint -IncludeCentral` met een kleur per status;
  - Synchroniseren nu, in de achtergrond, met een samenvatting per
    verbruikspunt;
  - Drift controleren en Herstellen;
  - automatisch vernieuwen elke 60 seconden.
- `Invoke-PSBarUiBackground`: een scriptblok in een aparte runspace met de
  module, met een wachtcursor en een uitgeschakelde knop, en daarna een
  callback via een `System.Windows.Forms.Timer`.
- Pure functies met unittests:
  - `Get-PSBarDashboardTab`;
  - `ConvertFrom-PSBarCountGrid`;
  - `Get-PSBarStockRowStyle`;
  - `Select-PSBarOrderLine`;
  - `Get-PSBarStatusColor`;
  - `Format-PSBarUiSyncSummary`;
  - `ConvertTo-PSBarUiMessage`;
  - `ConvertTo-PSBarUiLocalTime`.
- Snelkoppelingen in het startmenu van alle gebruikers:
  - **PSBar Tellen**, gemaakt door `Install-PSBar` op elk verbruikspunt;
  - **PSBar Beheer**, gemaakt door `Initialize-PSBarCentral`.

  Beide starten het dashboard zonder zichtbaar consolevenster. Een nieuwe
  resource `StartMenuShortcut` (Warning) maakt de snelkoppeling op een
  verbruikspunt deel van de gewenste toestand.
- Handmatig testplan `docs/testplan-dashboard.md`.
- Documentatie:
  - het dashboard per rol in de handleiding;
  - de lagen en threads in de architectuur;
  - WinForms tegenover WPF, PowerShell Universal en `Out-GridView` in
    design.md (keuze 18);
  - de roadmap.

### Gewijzigd

- `Install-PSBar` maakt op elk verbruikspunt ook de snelkoppeling. Lukt dat
  niet, dan staat dat in het bericht, maar de installatie faalt niet.
- `Initialize-PSBarCentral` maakt de snelkoppeling **PSBar Beheer**, en geeft
  een waarschuwing als dat niet lukt.
- `Get-PSBarDesiredState` heeft `ShortcutName`, `ShortcutProgram` en
  `ShortcutArguments`. `Test-PSBarConfiguration -Resource` en de volgorde van
  `Repair-PSBarEndpoint` kennen `StartMenuShortcut`.

### Opgelost

- Een barmedewerker kon niet opslaan: "attempt to write a readonly database".
  Dat gold voor het dashboard en ook voor `New-PSBarStockCount` in de console.
  - Alleen SYSTEM, Administrators en het serviceaccount mochten de database
    wijzigen.
  - `Grant-PSBarRoleAccess` geeft nu de groepen van de rollen Modify op de
    data- en logmap, via `Install-PSBar` op elk verbruikspunt en via
    `Initialize-PSBarCentral` (met de exportmap erbij).
  - De nieuwe resource `RoleGroupAccess` (Critical) bewaakt dat.
  - `Get-PSBarDesiredState` heeft daarvoor `RoleGroups`.
- Het dashboard bleef onzichtbaar na de herstart met `-STA`, omdat
  `Start-Process -WindowStyle Hidden` ook het dashboard verborg.
  - Nu verbergt PowerShell alleen zijn eigen console.
  - De snelkoppeling start in een normaal venster, niet meer geminimaliseerd;
    een oudere wordt aangepast.
- De tabellen van het dashboard zien er overal hetzelfde uit
  (`Set-PSBarUiGridStyle`, `Add-PSBarUiGridColumn`, `Set-PSBarUiRowColor`):
  - kolomkoppen in het vet, die op twee regels mogen in plaats van afgesneden
    te worden;
  - een minimale breedte per kolom, en getallen rechts uitgelijnd;
  - geen sortering op tekst;
  - na het laden is geen rij geselecteerd, en een geselecteerde gekleurde rij
    houdt haar kleur, iets donkerder.
- Een foutmelding in het dashboard toont "Exception calling … argument(s)"
  ook niet meer midden in de tekst, en een herhaalde zin maar één keer. Een
  database die alleen-lezen is, krijgt een uitleg in gewone taal.

## [1.3.0] - 2026-12-13

Fase 9, gMSA: de nachtelijke run kan draaien als een group managed service
account, zonder wachtwoord in Task Scheduler. `svc-psbar` blijft werken en
blijft de standaard.

### Toegevoegd

- `lab/New-PSBarLabGmsa.ps1`: maakt vanaf de Hyper-V-host, via PowerShell
  Direct, de KDS-rootsleutel en de gMSA `gmsa-psbar` op DC01 (alleen
  PSBAR-CENTRAL mag het wachtwoord ophalen, lid van `PSBar-Managers`), en
  installeert ze op PSBAR-CENTRAL met `Install-ADServiceAccount`; idempotent,
  met een samenvatting per stap.
- Een `ServiceAccount` die eindigt op `$` is een gMSA
  (`Test-PSBarGmsaAccount`). `Register-PSBarTask -Type DailyRun` registreert
  de taak dan met een principal met LogonType Password zonder wachtwoord;
  `-Credential` is niet nodig en wordt met een waarschuwing genegeerd. De
  gMSA krijgt het recht "Log on as a batch job" met dezelfde functie als
  `svc-psbar`.
- `Set-PSBarConfig -ServiceAccount`: schakelt om tussen `svc-psbar` en een
  gMSA zonder de andere sleutels (zoals `Mail`) te wijzigen.
- `Test-PSBarEndpoint -IncludeCentral` controleert bij een gMSA met
  `Test-ADServiceAccount` of de centrale host het wachtwoord kan ophalen, en
  geeft anders een `Warning` met `ServiceAccount:`.
- Unittests `Tests/Unit/Gmsa.Tests.ps1` en lab-test
  `Tests/Lab/Gmsa.Lab.Tests.ps1`: de nachtelijke run draait als de gMSA en
  bereikt beide verbruikspunten.
- Documentatie: overschakelen naar een gMSA en terug (installatie), de
  vergelijking tussen `svc-psbar` en een gMSA (design, keuze 17), het
  rechtenmodel (architectuur), het lab (lab.md), handleiding, configuratie en
  roadmap.

### Gewijzigd

- `Register-PSBarTask -Type DailyRun` geeft het `ServiceAccount` ook Modify op
  `DataPath`, `LogPath`, `ExportPath` en de map `runs` van de centrale host,
  en beperkt de map met geheimen tot SYSTEM, Administrators en het
  `ServiceAccount`. Zo krijgt een nieuw account na `Set-PSBarConfig` zijn
  rechten zonder `Initialize-PSBarCentral -Force`. Het resultaat heeft een
  eigenschap `ServiceAccess`.
- De functies die rechten geven, zoeken de SID op via `Get-PSBarAccountSid`.
  Een gMSA wordt via zijn SID lid van Remote Management Users; een gewoon
  account blijft via zijn naam toegevoegd worden.

### Opgelost

- `lab/New-PSBarLabGmsa.ps1` meldde in stap 1 een bruikbare KDS-rootsleutel
  terwijl er geen was (`@(Get-KdsRootKey)` is `@($null)`, en
  `$null -le (Get-Date)` is waar), waarna stap 2 faalde met "Key does not
  exist". Een sleutel telt nu alleen met een KeyId, een `EffectiveTime` in
  het verleden en `Test-KdsRootKey` `True` (`Select-LabUsableKdsRootKey`,
  met een unittest); de dienst `kdssvc` wordt gestart als ze niet draait.
- De labscripts ruimen hun PowerShell Direct-sessies ook onder `-WhatIf` op
  (`Remove-PSSession -WhatIf:$false`).

## [1.2.0] - 2026-12-11

Fase 8, desired state: PSBar weet hoe elk verbruikspunt eruit moet zien,
spoort afwijkingen op en herstelt ze. De verbruikspunten kunnen uit een
AD-groep komen.

### Toegevoegd

- Zes resources in `PSBar/Private/DesiredState/Resources`, elk in een eigen
  bestand met hetzelfde contract (Get, Test, Set, Report): ModuleVersion,
  Configuration (vergeleken via een SHA256-hash, zonder de commentaarregels),
  SchemaVersion, ServiceAccountAccess, MaintenanceTask en EventLogSource.
  `Get-PSBarDesiredState` berekent de gewenste toestand uit de centrale
  configuratie en het manifest.
- `Test-PSBarConfiguration` (rol Admin): vergelijkt elk verbruikspunt met zijn
  gewenste toestand, parallel, en geeft een `PSBar.Drift`-object per
  afwijking. Een onbereikbare host geeft `Reachable = $false`, geen fout.
- `Repair-PSBarEndpoint` (rol Admin): herstelt de afwijkingen in een vaste
  volgorde (ModuleVersion eerst), test daarna opnieuw en meldt per afwijking
  `Repaired`, `NotRepaired`, `Failed` of `Unreachable`. Ondersteunt `-WhatIf`;
  een host zonder drift wordt niet aangeraakt.
- `Test-PSBarEndpoint` heeft een kolom `DriftCount`; een kritieke afwijking
  geeft een melding `Drift:` en status `Warning`.
- De nachtelijke run heeft een stap `Drift`, en het dagrapport een sectie met
  de afwijkingen.
- Configuratie: `EndpointSource` (`Config` of `ADGroup`, standaard `Config`)
  en `EndpointGroup` (standaard `PSBar-Endpoints`). `Get-PSBarEndpointList`
  geeft de verbruikspunten uit de configuratie of uit de AD-groep, met
  `[adsisearcher]` (geen RSAT nodig), ook via geneste groepen; de
  beschrijving van de computer wordt de `LocationName`.
- `lab/Initialize-PSBarLabDirectory.ps1` maakt de groep `PSBar-Endpoints`
  met PSBAR-CAFE (`Cafetaria`) en PSBAR-AFD1 (`Afdelingsbar`): dezelfde
  namen als in `Endpoints`, zodat overschakelen naar `ADGroup` geen
  afwijking geeft.
- Lab-test `Tests/Lab/DesiredState.Lab.Tests.ps1`: de onderhoudstaak en de
  Event Log-bron verwijderen op PSBAR-CAFE, opsporen, herstellen.
- De documentatie (handleiding, architectuur, configuratie, roadmap) en
  `about_PSBar` beschrijven de gewenste toestand. `design.md` vergelijkt met
  PowerShell DSC en Group Policy (keuze 15) en kiest `[adsisearcher]` boven
  `Get-ADGroupMember` (keuze 16).

### Gewijzigd

- Alle cmdlets die `Endpoints` uit de configuratie lazen
  (`Install-PSBar`, `Sync-PSBarData`, `Test-PSBarEndpoint` en de nachtelijke
  run), gebruiken `Get-PSBarEndpointList`. Met de standaard
  `EndpointSource = 'Config'` verandert er niets.
- `Install-PSBar` schrijft het configuratiebestand van een verbruikspunt via
  `ConvertTo-PSBarEndpointConfigText`, dezelfde tekst als de gewenste
  toestand.

## [1.1.0] - 2026-12-10

Fase 7, activiteiten: een activiteitenkalender, factoren die PSBar zelf leert,
en een bestelvoorstel dat rekening houdt met de activiteiten die nog komen.

### Toegevoegd

- Migratie `005_activities.sql` met de tabellen `ActivityType`, `Activity` en
  `ActivityFactor`.
- `New-PSBarActivityType`, `Get-PSBarActivityType`, `New-PSBarActivity`,
  `Get-PSBarActivity` en `Remove-PSBarActivity`: een activiteitenkalender op
  de centrale host, voor één locatie of voor alle locaties, ook in te lezen
  uit een CSV-bestand.
- `Import-PSBarActivity`: activiteiten inlezen uit een iCalendar-bestand
  (`.ics`) van Outlook of Google Agenda, met een trefwoord per
  activiteitstype; afgebroken regels, hele dagen en tijdzones worden
  gelezen.
- `Update-PSBarActivityFactor`: leert na elke activiteit per activiteitstype
  en productcategorie hoeveel het verbruik verandert, met exponentiële
  afvlakking (`ActivityLearningRate`, standaard 0.3). Migratie
  `006_activity_processed.sql` houdt bij welke activiteiten verwerkt zijn.
  De nachtelijke run heeft een nieuwe stap `Factors`.
- `Get-PSBarForecast`: het verwachte verbruik per product en locatie, dag per
  dag, met de factoren van de geplande activiteiten (de hoogste factor bij
  meerdere activiteiten op één dag).
- Het bestelvoorstel houdt rekening met de geplande activiteiten: nieuwe
  kolommen `PlannedActivities` en `ExpectedConsumption`, en Reason
  `Activity` als een activiteit de bestelling verhoogt. Zonder geplande
  activiteiten blijft het voorstel hetzelfde. De export krijgt de kolom
  `PlannedActivities` achteraan.
- `lab/New-PSBarDemoHistory.ps1` maakt twee voorbije feesten en een
  familiedag met duidelijk hoger verbruik (vooral bier en frisdrank), en gaat
  met `-Continue` verder vanaf de nieuwste telling van elke locatie. Nieuwe
  Lab-test `Tests/Lab/Activities.Lab.Tests.ps1`.
- De handleiding, de architectuur, de ontwerpkeuzes en de configuratie
  beschrijven de activiteiten; `about_PSBar` noemt de nieuwe cmdlets.
- De catalogus (`Get-PSBarCatalog`, `Import-PSBarCatalog`) brengt de
  activiteitstypes en de activiteiten van een verbruikspunt mee; een
  activiteit die centraal verwijderd werd, verdwijnt ook op het
  verbruikspunt.

### Opgelost

- `Update-PSBarActivityFactor` stopte als in een categorie tijdens een
  activiteit niets verkocht was (factor 0). Dat is nu geen meting; de andere
  categorieën worden geleerd.
- `lab/New-PSBarDemoHistory.ps1 -Continue` plant demo-activiteiten alleen nog
  op dagen die elke locatie in die run simuleert.
- De test van `about_PSBar` slaagt ook op een host waar PSBar geïnstalleerd
  is.
- `docs/lab.md` en `docs/probleemoplossing.md` (problemen 10 tot 14): de tests
  draaien in een nieuw `powershell.exe`, niet rechtstreeks in een remote
  sessie.

## [1.0.0] - 2026-12-06

De eerste volledige versie: documentatie, experimenten, demo en een strengere
kwaliteitscontrole.

### Toegevoegd

- Volledige comment-based help voor elke publieke cmdlet: een beschrijving per
  parameter, minstens twee voorbeelden, en onder NOTES de rol, de host en wat
  er verandert.
- Het helponderwerp `about_PSBar` (`Get-Help about_PSBar`).
- Documentatie in `docs/`: installatie, configuratie, handleiding per rol,
  architectuur met Mermaid-diagrammen, ontwerpkeuzes met de geteste
  alternatieven, probleemoplossing, bronnen in APA 7, en een opzet voor de
  analyse.
- `experiments/`: vijf scripts die de technologische keuzes vergelijken
  (SQLite-provider, opslagformaat, back-upmethode, mailmethode, Excel-export)
  en hun resultaat als JSON bewaren.
- `demo/Start-PSBarDemo.ps1`: de hele flow stap voor stap vanaf de centrale
  host.
- `lab/Reset-PSBarLab.ps1`: alle VM's terug naar hetzelfde checkpoint.
- Tests die elk script in `lab/`, `experiments/` en `demo/` laten parsen en op
  ASCII en help controleren, en tests die de help van elke cmdlet controleren.
- `Tests/Integration/SqliteCompatibility.Tests.ps1`: toont de SQLite-versie,
  voert elke SQL-functie van de module uit op die versie, en weigert SQL die
  nieuwer is dan SQLite 3.8.8.3.
- Code coverage van Pester in de CI, met het percentage in de uitvoer en in de
  samenvatting van de job.
- Deze changelog.

### Gewijzigd

- De README is de ingang van het project, met de status van de CI, de uitrol
  in twee commando's en links naar alle documenten.
- PSScriptAnalyzer blokkeert de build nu ook bij een waarschuwing, met een
  vaste versie (1.25.0). Alle waarschuwingen in de module zijn opgelost; een
  regel die bewust genegeerd wordt, heeft een `SuppressMessageAttribute` met
  de reden.
- `Install-PSBar` geeft waarden aan de verbruikspunten door met `$using:`.
- `Backup-PSBarDatabase` gebruikt altijd de Online Backup API van SQLite, ook
  op PowerShell 7, in plaats van `VACUUM INTO` vanaf SQLite 3.27. Zo draait op
  Windows PowerShell 5.1 en PowerShell 7 dezelfde code, en testen beide shells
  het pad dat de geplande taak gebruikt.

## [0.6.0] - 2026-12-03

Geplande taken, serviceaccount, back-up en herstel.

### Toegevoegd

- `ServiceAccount` in de configuratie. `Initialize-PSBarCentral` en
  `Install-PSBar` geven dat account schrijfrechten op de PSBar-mappen en, op de
  verbruikspunten, lidmaatschap van Remote Management Users. Het wordt nooit
  beheerder.
- `Save-PSBarCredential`: een credential (bijvoorbeeld voor SMTP) versleuteld
  met DPAPI in een afgeschermde map; `Mail.CredentialName` gebruikt het.
- `Invoke-PSBarScheduledRun`: de nachtelijke run met synchronisatie,
  minimumvoorraad, bestelvoorstel op de dagen in `ProposalDays`, dagrapport per
  mail en een JSON-verslag. Exitcode 0, 1 of 2.
- `Invoke-PSBarMaintenance`: integriteitscontrole, back-up met `VACUUM INTO`
  (SQLite 3.27 of nieuwer) of de Online Backup API, opruimen na
  `BackupRetentionDays`.
- `Restore-PSBarDatabase`: een back-up terugzetten, met een veiligheidskopie.
- `Register-PSBarTask` en `Unregister-PSBarTask` voor de taken `DailyRun` en
  `Maintenance`; `Install-PSBar` registreert de onderhoudstaak op elk
  verbruikspunt.
- `Initialize-PSBarCentral -InstallModule`: de module voor alle gebruikers
  installeren.
- `Get-PSBarHostStatus`, en controles op de taken en back-ups in
  `Test-PSBarEndpoint`, met `-IncludeCentral`.
- Configuratiesleutels `ExportPath`, `ScheduleTime`, `ProposalDays` en
  `BackupRetentionDays`.
- Lab-tests voor de geplande taken.

### Opgelost

- De taak `DailyRun` startte niet (0x80070569): `Register-PSBarTask` geeft het
  serviceaccount nu het recht "Log on as a batch job".
- `Get-PSBarHostStatus` meldt een taak die niet kon starten.
- `Grant-PSBarBatchLogonRight` werkt ook onder `-WhatIf`.
- `Sync-PSBarLabRepo` kopieert alleen gewijzigde bestanden en struikelt niet
  meer over een DLL die in gebruik is.

## [0.5.0] - 2026-12-03

Verbruik en bestelvoorstel.

### Toegevoegd

- `Get-PSBarConsumption`: het verbruik per product uit opeenvolgende tellingen
  en leveringen, met anomalieën die niet meetellen.
- `Get-PSBarOrderProposal`: een bestelvoorstel per leverancier en locatie op
  basis van verbruik, levertijd, bestelfrequentie, minimumvoorraad en
  verpakking.
- `Export-PSBarOrderProposal`: export naar Excel (ImportExcel) of CSV in UTF-8
  met BOM.
- `Send-PSBarOrderProposal` en `Send-PSBarMail`, met `Mail.DeliveryMethod`
  `Smtp` of `PickupDirectory`.
- `New-PSBarStockCount -CountedUtc` voor tellingen van vroeger.
- `lab/New-PSBarDemoHistory.ps1` voor demogeschiedenis, en Lab-tests voor het
  bestelvoorstel.

### Opgelost

- De module laadde niet door `$date:` in een tekst van
  `Send-PSBarOrderProposal`.

## [0.4.0] - 2026-12-03

Synchronisatie.

### Toegevoegd

- `Sync-PSBarData`: de verbruikspunten synchroniseren in vier stappen
  (ophalen, centraal bewaren, bevestigen, loggen), bestand tegen een crash.
- `Export-PSBarPendingData`, `Merge-PSBarPendingData` en `Complete-PSBarSync`.
- `Get-PSBarSyncLog` en de migraties 003 en 004 voor de tabel `SyncLog`.
- `SyncBatchSize` en `StaleSyncHours` in de configuratie.
- De status van de synchronisatie en een voorraadcontrole in
  `Test-PSBarEndpoint`.
- Lab-tests voor de synchronisatie.

### Opgelost

- `Sync-PSBarData` met één host en met lege Id's.

## [0.3.0] - 2026-12-03

Rollen, catalogus, tellingen en de uitrol naar de verbruikspunten.

### Toegevoegd

- Rollen via AD-groepen (`Teller`, `Manager`, `Admin`), hiërarchisch.
- Cmdlets voor leveranciers, producten, de catalogus, tellingen, leveringen en
  de voorraad.
- `Initialize-PSBarCentral` om de centrale host in één keer klaar te zetten,
  met een democatalogus.
- `Install-PSBar` om PSBar, PSSQLite, de configuratie en de catalogus uit te
  rollen naar de verbruikspunten, met controles vooraf
  (`Test-PSBarPrerequisite`).
- `Test-PSBarEndpoint` om de verbruikspunten te controleren.
- PSSQLite 1.1.0 meegeleverd in `PSBar/vendor`.
- Labscripts die onbeheerd vanaf de Hyper-V-host draaien:
  `Invoke-PSBarLabSetup.ps1` en `Sync-PSBarLabRepo.ps1`.

### Opgelost

- Upsert met `ON CONFLICT` vervangen door `INSERT` of `UPDATE`, voor de oudere
  SQLite onder Windows PowerShell 5.1.
- Controles op het Administrator-account en het DSRM-wachtwoord voor de
  promotie van DC01 (fout 8200).
- Herhaalpogingen bij afgebroken PowerShell Direct-sessies en expliciete
  accountnamen in de labscripts.
- DNS-registratie van de leden van het domein en controle van hun A-records.

## [0.2.0] - 2026-11-27

De basis van de module.

### Toegevoegd

- Manifest en loader van de module.
- De configuratie: voorbeeldbestand, validatie, `Get-PSBarConfig` met cache
  en `Set-PSBarConfig`.
- `Write-PSBarLog` naar een logbestand en het Windows-eventlog.
- SQLite-hulpfuncties voor queries en transacties, het eerste schema met
  migraties, en `Initialize-PSBarDatabase`.
- De CI in GitHub Actions op Windows PowerShell 5.1 en PowerShell 7.

## [0.1.0] - 2026-11-27

Het lab.

### Toegevoegd

- Scripts om het lab `bar.lab` op te bouwen: basisconfiguratie van een host,
  promotie van DC01, OU's, groepen en accounts, domain join en een controle
  van het lab.

[1.5.2]: https://github.com/MarwanMakouh/powershell-project/compare/v1.5.1...v1.5.2
[1.5.1]: https://github.com/MarwanMakouh/powershell-project/compare/v1.5.0...v1.5.1
[1.5.0]: https://github.com/MarwanMakouh/powershell-project/compare/v1.4.1...v1.5.0
[1.4.1]: https://github.com/MarwanMakouh/powershell-project/compare/v1.4.0...v1.4.1
[1.4.0]: https://github.com/MarwanMakouh/powershell-project/compare/v1.3.0...v1.4.0
[1.3.0]: https://github.com/MarwanMakouh/powershell-project/compare/v1.2.0...v1.3.0
[1.2.0]: https://github.com/MarwanMakouh/powershell-project/compare/v1.1.0...v1.2.0
[1.1.0]: https://github.com/MarwanMakouh/powershell-project/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/MarwanMakouh/powershell-project/compare/v0.6.0...v1.0.0
[0.6.0]: https://github.com/MarwanMakouh/powershell-project/compare/v0.5.0...v0.6.0
[0.5.0]: https://github.com/MarwanMakouh/powershell-project/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/MarwanMakouh/powershell-project/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/MarwanMakouh/powershell-project/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/MarwanMakouh/powershell-project/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/MarwanMakouh/powershell-project/releases/tag/v0.1.0
