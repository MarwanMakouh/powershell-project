# Roadmap

Het MVP van PSBar is af: **versie 1.0.0** (tag `v1.0.0` op `main`). Het rolt
zichzelf uit naar de verbruikspunten, geeft rechten via AD-groepen,
synchroniseert de lokale databases naar de centrale host, draait elke nacht
een geplande run met dagrapport en back-up, en controleert de status van elke
host. Wat het MVP doet, staat in de [README](../README.md) en de
[handleiding](handleiding.md).

Deze pagina beschrijft de uitbreidingen die daarop volgen. Elke uitbreiding
wordt op een eigen branch gebouwd en pas naar `main` gemerged als ze af is:
met tests, bijgewerkte documentatie en een regel in de
[CHANGELOG](../CHANGELOG.md). Een uitbreiding mag het MVP nooit breken. De
volledige regels staan in `CLAUDE.md`, sectie "Extra's".

**Waar de verwijzingen naar verwijzen.** De SWOT en de rubriekcriteria komen
uit het goedgekeurde productvoorstel. De SWOT beschrijft de huidige situatie
in de cafetaria, zoals ze in het voorstel stond. De latere, uitgewerkte SWOT
staat in de [analyse](analyse.md#swot-van-de-huidige-situatie):

| | Positief | Negatief |
|---|---|---|
| **Intern** | Kleine, stabiele catalogus. Eén vaste verantwoordelijke. Kennis van het proces van binnenuit. Windows-domein aanwezig. | Geen registratie, geen kassasysteem, geen centrale opslag of back-up. Wisselende medewerkers zonder IT-achtergrond. Geen serverinfrastructuur ter plaatse. |
| **Extern** | Onderbouwde bestellingen. Historiek als basis voor voorspelling. Eén werkwijze over alle verbruikspunten. Uitbreidbaar naar andere afdelingen. | Tool die niet gebruikt wordt omdat tellen trager is dan kijken. Host die offline blijft. Verlies van een lokale database. Afhankelijkheid van één beheerder. |

De rubriekcriteria zijn: Analyse, Design, Kennisverwerving, Usability,
Robust, Uitbreidbaarheid, Best practices en structuur, en Testing.

## Overzicht

| Fase | Uitbreiding | Branch | Versie | Status | Herkomst |
|---|---|---|---|---|---|
| 7 | [Activiteiten](#fase-7-activiteiten) | `extra/activiteiten` | 1.1.0 | Af (tag `v1.1.0`) | voorstel; import uit iCalendar bijgekomen |
| 8 | [Desired state](#fase-8-desired-state) | `extra/desired-state` | 1.2.0 | Af (tag `v1.2.0`) | voorstel |
| 9 | [gMSA](#fase-9-gmsa) | `extra/gmsa` | 1.3.0 | Af (tag `v1.3.0`) | bijgekomen tijdens het bouwen |
| 10 | [Dashboard](#fase-10-dashboard) | `extra/dashboard` | 1.4.0 | Af (tag `v1.4.0`) | voorstel |
| 10b | [Moderne look van het dashboard](#fase-10b-moderne-look-van-het-dashboard) | `extra/dashboard-modern` | 1.4.1 | Af (tag `v1.4.1`) | bijgekomen na de labtest |
| 10c | [Dashboard met zijbalk](#fase-10c-dashboard-met-zijbalk) | `extra/dashboard-sidebar` | 1.5.0 | Af (tag `v1.5.0`) | gekozen uit ontwerpen na fase 10b |
| 11 | [HTML-rapport](#fase-11-html-rapport-optioneel) (optioneel) | – | – | Bewust niet gedaan | voorstel (zonder PDF) |

De volgorde is ook de volgorde van bouwen. De deadline van het project is
8 januari 2027; vanaf 4 januari komt er geen nieuwe code meer bij. Wat dan
niet af is, blijft op zijn branch en komt niet in `main`.

## Fase 7: Activiteiten

**Wat het doet.** Een kalender van activiteiten per verbruikspunt, zoals een
feest, een sportdag of een examenperiode. Activiteiten kunnen ingevoerd
worden of geïmporteerd uit een iCalendar-bestand (`.ics`), zodat een bestaande
agenda niet overgetypt moet worden. PSBar leert per soort activiteit een
factor: hoeveel meer (of minder) er die dag verbruikt wordt dan normaal. Die
factor wordt bijgesteld met exponentiële afvlakking, zodat recente
activiteiten zwaarder wegen dan oude. Het bestelvoorstel houdt rekening met
de activiteiten die nog komen.

**Waarom het waarde heeft.** Het voorstel noemt het probleem al in de
context: bij activiteiten stijgt het verbruik sterk en ontstaan er
regelmatig tekorten. Het bestelvoorstel van het MVP rekent met het
gemiddelde verbruik van de laatste 28 dagen en ziet een activiteit die eraan
komt niet. Na het feest trekt het verbruik van die ene dag het gemiddelde dan
wekenlang omhoog. Met de kalender wordt het voorstel beter voor en na een
activiteit.

- **SWOT:** zet de kans "Historiek als basis voor voorspelling" om in een
  functie, en maakt de kans "Onderbouwde bestellingen" sterker.
- **Rubriek:** **Design**: het voorstel noemt de activiteitengestuurde
  verbruiksvoorspelling het originele element van het ontwerp.
  **Kennisverwerving**: iCalendar en exponentiële afvlakking zijn nieuw.
- **Herkomst:** uit het voorstel ("Verbruiksvoorspelling"). De import uit
  iCalendar kwam erbij tijdens het bouwen.

**Branch** `extra/activiteiten` · **Versie** 1.1.0 · **Status** Af, gemerged naar `main` (tag `v1.1.0`)

## Fase 8: Desired state

**Wat het doet.** PSBar beschrijft per verbruikspunt hoe het eruit moet zien:
de module en haar versie, de configuratie, de mappen en hun rechten, de
geplande taak, de Event Log-bron en het lidmaatschap van het serviceaccount.
Elk onderdeel is een resource met hetzelfde contract: **Get** (hoe is het
nu), **Test** (klopt het met de gewenste toestand) en **Set** (zet het
recht). Daarmee kan PSBar afwijkingen (drift) opsporen en herstellen. De
verbruikspunten worden niet meer met de hand in `Endpoints` van de
configuratie gezet, maar ontdekt via een AD-groep, met `[adsisearcher]`.

**Waarom het waarde heeft.**
- `Test-PSBarEndpoint` meldt een probleem, maar herstelt niets.
- `Install-PSBar` doet niets op een verbruikspunt dat al de juiste versie
  heeft (`UpToDate`). Een verwijderde taak, gewijzigde maprechten of een met
  de hand aangepaste configuratie blijft dus fout tot iemand
  `Install-PSBar -Force` uitvoert.
- Een verbruikspunt toevoegen vraagt nu een aanpassing in het
  configuratiebestand. Met ontdekking via een AD-groep is het genoeg om de
  computer in die groep te zetten. Dat schaalt beter.

- **SWOT:** verkleint de bedreiging "Afhankelijkheid van één beheerder":
  herstel wordt één commando in plaats van kennis over wat er mis kan zijn.
  Ondersteunt de kans "Eén werkwijze over alle verbruikspunten": elke host
  wordt naar dezelfde gewenste toestand gebracht. Steunt op de sterkte
  "Windows-domein aanwezig" voor de ontdekking via AD.
- **Rubriek:** **Robust**: drift wordt opgespoord en hersteld in plaats van
  alleen gemeld. **Uitbreidbaarheid**: een nieuwe resource volgt hetzelfde
  contract, en een verbruikspunt toevoegen wordt een groepslidmaatschap in
  plaats van een configuratiewijziging.
- **Herkomst:** uit het voorstel: "Desired state en driftdetectie" en
  "Verbruikspunten ontdekken via Active Directory" staan er als twee extra's.
  Het resourcecontract met Get, Test en Set is de uitwerking tijdens het
  bouwen.

**Branch** `extra/desired-state` · **Versie** 1.2.0 · **Status** Af, gemerged naar `main` (tag `v1.2.0`)

**Zoals gebouwd.** Zes resources (ModuleVersion, Configuration,
SchemaVersion, ServiceAccountAccess, MaintenanceTask, EventLogSource), elk
met Get, Test, Set en Report. `Test-PSBarConfiguration` spoort drift op,
`Repair-PSBarEndpoint` herstelt ze in een vaste volgorde, en
`Test-PSBarEndpoint` en het dagrapport tonen ze. De verbruikspunten komen
uit `Endpoints` of, met `EndpointSource = 'ADGroup'`, uit een AD-groep via
`[adsisearcher]`. De mappen worden gecontroleerd via de rechten van het
serviceaccount op de datamap; de vergelijking met DSC en Group Policy staat
in [design.md](design.md) (keuzes 15 en 16).

## Fase 9: gMSA

**Wat het doet.** De nachtelijke run draait als een group Managed Service
Account (gMSA) in plaats van als een gewoon serviceaccount met een
wachtwoord. Active Directory beheert dat wachtwoord en wijzigt het
automatisch; niemand kent het.

**Waarom het waarde heeft.** In het MVP slaat Task Scheduler het wachtwoord
van `svc-psbar` op. Wijzigt dat wachtwoord, dan moet iemand de taak opnieuw
registreren, anders start de nachtelijke run niet meer. Een gMSA neemt dat
weg en sluit aan bij de regel "nooit wachtwoorden in code of configuratie".
De [ontwerpkeuzes](design.md#7-account-voor-de-geplande-taak) noemen het al
als de logische volgende stap.

- **SWOT:** verkleint de bedreiging "Afhankelijkheid van één beheerder":
  niemand hoeft een wachtwoord bij te houden of de taak na een wijziging
  opnieuw te registreren. Steunt op de sterkte "Windows-domein aanwezig".
- **Rubriek:** **Robust**: de nachtelijke run valt niet meer stil na een
  wachtwoordwijziging. **Best practices en structuur**: geen wachtwoord meer
  in Task Scheduler. Dat sluit aan bij het voorstel: "credentials versleuteld
  opgeslagen, nooit in configuratie".
- **Herkomst:** bijgekomen tijdens het bouwen. Bij de geplande taken bleek
  dat een S4U-taak geen netwerkcredentials heeft, en dat een taak met een
  opgeslagen wachtwoord het recht "Log on as a batch job" nodig heeft
  (fout 0x80070569, zie [probleemoplossing](probleemoplossing.md)). De gMSA
  is het antwoord op beide.

**Zoals gebouwd.** `lab/New-PSBarLabGmsa.ps1` maakt de KDS-rootsleutel en de
gMSA `gmsa-psbar` en installeert ze op PSBAR-CENTRAL. Een `ServiceAccount`
die eindigt op `$` is een gMSA: `Register-PSBarTask` registreert de taak dan
zonder wachtwoord, en de rechten (batch-logon, Remote Management Users,
Modify op de mappen) gaan naar de gMSA zoals naar `svc-psbar`.
`Set-PSBarConfig -ServiceAccount` schakelt om zonder de rest van de
configuratie te raken, en `Test-PSBarEndpoint -IncludeCentral` controleert met
`Test-ADServiceAccount` of de centrale host het wachtwoord kan ophalen.
`svc-psbar` blijft de standaard: een credential voor de mail
(`Save-PSBarCredential`) kan met een gMSA niet. De afweging staat in
[design.md](design.md#17-svc-psbar-of-een-gmsa-versie-130) (keuze 17).

**Branch** `extra/gmsa` · **Versie** 1.3.0 · **Status** Af, gemerged naar `main` (tag `v1.3.0`)

## Fase 10: Dashboard

**Wat het doet.** Een WinForms-venster dat de status van alle verbruikspunten,
de laatste synchronisaties, de geplande taken en het bestelvoorstel toont. Het
dashboard heeft geen eigen logica: het roept dezelfde cmdlets aan als de
console. Wat het nodig heeft om objecten om te zetten naar wat het venster
toont, zit in pure functies (zelfde invoer, zelfde uitvoer, geen
neveneffecten), en die hebben eigen tests.

**Waarom het waarde heeft.** In het MVP komt de status uit de console
(`Test-PSBarEndpoint`, `Get-PSBarHostStatus`) en uit het dagrapport per mail.
Dat werkt voor een beheerder, maar wie niet met PowerShell werkt, heeft een
overzicht nodig dat hij kan openen. De
[ontwerpkeuzes](design.md#10-dashboard) kozen bewust voor geen dashboard in
het MVP, met de opmerking dat het later bovenop dezelfde cmdlets kan komen.
Door de logica in de cmdlets en de pure functies te houden, blijft het
dashboard dun en testbaar.

- **SWOT:** pakt de bedreiging "Tool die niet gebruikt wordt omdat tellen
  trager is dan kijken" aan. Het voorstel noemt die bedreiging uitdrukkelijk
  als de reden voor het dashboard. Helpt ook bij de zwakte "Wisselende
  medewerkers zonder IT-achtergrond".
- **Rubriek:** **Usability**: het voorstel noemt het dashboard bij de
  doelgroep "een barmedewerker, geen beheerder". **Uitbreidbaarheid**: een
  UI die enkel publieke cmdlets aanroept. **Testing**: de omzettingen zijn
  pure functies met tests.
- **Herkomst:** uit het voorstel ("een WinForms-dashboard zonder eigen
  bedrijfslogica"; WinForms staat ook in de designkeuzes van het voorstel).

**Zoals gebouwd.** `Show-PSBarDashboard` opent een WinForms-venster met
tabbladen per rol en HostRole:

| Tabblad | Wat je ermee doet |
|---|---|
| Tellen | een telling invoeren, met controle tijdens het typen; een levering registreren |
| Voorraad | rood onder het minimum, grijs nooit geteld, filter "Enkel onder minimum" |
| Bestellen | filters op leverancier en locatie, export naar Excel, mail naar de verantwoordelijke |
| Status | kleur per host, synchroniseren, drift controleren en herstellen, elke 60 seconden vernieuwen |

- **Achtergrond.** Trage acties draaien in een aparte runspace, zodat het
  venster blijft reageren.
- **Pure functies.** De regels zitten in pure functies met unittests.
- **Testplan.** Het handmatige testplan staat in
  [testplan-dashboard.md](testplan-dashboard.md).
- **Snelkoppelingen.** `Install-PSBar` en `Initialize-PSBarCentral` maken
  **PSBar Tellen** en **PSBar Beheer** in het startmenu. De snelkoppeling op
  een verbruikspunt is ook een resource van de gewenste toestand. De
  afweging tegenover WPF, PowerShell Universal en `Out-GridView` staat in
  [design.md](design.md#18-het-dashboard-versie-140) (keuze 18).

**Branch** `extra/dashboard` · **Versie** 1.4.0 · **Status** Af, gemerged naar `main` (tag `v1.4.0`)

## Fase 10b: Moderne look van het dashboard

Na de labtest van fase 10 werkte alles, maar het venster zag eruit als een
klassiek Windows-programma: grijze 3D-knoppen, klassieke tabbladen en harde
kleuren. Deze fase verandert alleen de opmaak, geen gedrag:

- **Eén kleurenschema.** Elke kleur en het lettertype komen uit
  `Get-PSBarUiTheme`, een pure functie. Een test controleert dat elke tekst
  genoeg contrast heeft met zijn achtergrond.
- **Een donkere titelbalk** met de host, de gebruiker en de rol.
- **Navigatieknoppen** in plaats van de klassieke tabbladen.
- **Platte knoppen.** De hoofdactie van elk tabblad is blauw, de rest wit,
  en een knop die niet kan, is grijs.
- **Rustige tabellen** zonder kader, met zachtere rijkleuren.

De afweging staat in [design.md](design.md#19-de-moderne-look-van-het-dashboard-versie-141)
(keuze 19).

**Branch** `extra/dashboard-modern` · **Versie** 1.4.1 · **Status** Af, gemerged naar `main` (tag `v1.4.1`). Testplan G geslaagd in het lab.

## Fase 10c: Dashboard met zijbalk

Na fase 10b koos de student uit ontwerpen als afbeelding: een zijbalk met
kerncijfers, versie 2, in indigo, met een kaart per host bij Status. Daarna
kwamen er een knop voor een nieuw product, een zoekveld en sneller starten
bij. In vier stappen:

1. **Zijbalk, bovenbalk en kerncijfers.** Een witte zijbalk met een knop per
   tabblad, een bovenbalk met de titel, en per tabblad vier cijfers uit pure
   functies.
2. **Hostlijst en filterknoppen.** Status toont een kaart per host, de
   problemen bovenaan, met een filter Alle of Problemen. Tellen en Voorraad
   filteren met knoppen in plaats van keuzelijsten en vinkjes.
3. **Sneller starten en skeleton loading.** Het venster verschijnt meteen.
   Een tabblad laadt bij de eerste klik, in een gedeelde pool van
   achtergrondrunspaces, met grijze balkjes tot de gegevens er zijn.
4. **Zoekveld en Nieuw product.** Een zoekveld in de bovenbalk, en een
   zijpaneel op Voorraad waarmee een manager centraal een product toevoegt.

De module samenvoegen tot één bestand bleef liggen: eerst meten (testplan H).
De afweging staat in [design.md](design.md#20-het-dashboard-in-versie-150)
(keuze 20).

**Branch** `extra/dashboard-sidebar` · **Versie** 1.5.0 · **Status** Af, gemerged naar `main` (tag `v1.5.0`). Testplannen A tot en met H geslaagd in het lab op 16-12-2026.

## Fase 11: HTML-rapport (optioneel)

**Wat het doet.** Een zelfstandig HTML-bestand met de status van de omgeving,
de synchronisaties en het bestelvoorstel. Het bestand heeft geen server en
geen extra bestanden nodig, en opent in elke browser.

**Waarom het waarde heeft.** Het rapport kan als bijlage mee met het
dagrapport, of gedeeld worden met iemand die geen toegang heeft tot de
servers, zonder dat die Excel, PowerShell of een dashboard nodig heeft.

- **SWOT:** verkleint de bedreiging "Afhankelijkheid van één beheerder": de
  verantwoordelijke ziet de toestand zonder de beheerder of de servers.
  Ondersteunt de kans "Onderbouwde bestellingen" met een leesbaar overzicht.
- **Rubriek:** **Usability**.
- **Herkomst:** uit het voorstel ("Rapportage naar HTML en PDF"). Alleen het
  HTML-deel kwam op de roadmap; zie "Bewust niet gedaan".

**Waarom ze niet gebouwd werd.** Het HTML-rapport voegde weinig toe ten
opzichte van het dagrapport per mail en de Excel-export, en de tijd ging naar
de analyse en de documentatie.

**Status** Bewust niet gedaan

## Herkomst van de uitbreidingen

Het voorstel noemde vijf extra's. Zo zijn ze terechtgekomen:

| Extra uit het voorstel | Waar het nu staat |
|---|---|
| Desired state en driftdetectie | fase 8 |
| Verbruiksvoorspelling | fase 7, aangevuld met de import uit iCalendar |
| Verbruikspunten ontdekken via Active Directory | fase 8, samen met desired state |
| Back-up en restore | **al gebouwd in het MVP** (v0.6.0): `Invoke-PSBarMaintenance` maakt elke nacht een back-up op elke host, `Restore-PSBarDatabase` zet hem terug. Anders dan in het voorstel staat de back-up op de host zelf, niet op een centrale locatie; de gegevens van de verbruikspunten staan na de synchronisatie wel ook centraal. |
| Rapportage naar HTML en PDF, en een WinForms-dashboard | fase 10 (dashboard); fase 11 (HTML) werd bewust niet gedaan |

Bijgekomen tijdens het bouwen:

| Extra | Waarom |
|---|---|
| gMSA (fase 9) | uit de problemen met het account van de geplande taak: S4U heeft geen netwerkcredentials, en een opgeslagen wachtwoord vraagt onderhoud en het recht "Log on as a batch job" |
| Import uit iCalendar (in fase 7) | een activiteitenkalender bestaat meestal al ergens; importeren voorkomt dat iemand ze overtypt |

## Bewust niet gedaan

Wat overwogen werd, maar niet gebouwd. De meeste afwegingen staan
uitgebreider in de [ontwerpkeuzes](design.md).

| Overwogen | Waarom niet |
|---|---|
| Een databaseserver (MySQL) in plaats van SQLite | Een server per verbruikspunt is installatie en beheer op elke locatie; één centrale server werkt niet zonder netwerk. Een verbruikspunt moet offline kunnen werken. |
| Eén gedeelde database voor alle verbruikspunten | Werkt niet zonder netwerk, en een SQLite-bestand op een netwerkshare is onveilig. PSBar synchroniseert rij per rij. |
| De verbruikspunten zelf laten duwen naar de centrale host | Dan heeft elk verbruikspunt credentials voor de centrale host nodig, en bepaalt niemand het tempo. De centrale host haalt de gegevens op. |
| Een eigen agent of service op de verbruikspunten | WinRM en Task Scheduler zitten in Windows, zijn beheerbaar vanuit PowerShell en houden zelf een geschiedenis bij. Een eigen agent is extra software op elke host. |
| Remoting over SSH | Bestaat niet in Windows PowerShell 5.1, waarin de servers draaien. |
| CredSSP of Kerberos-delegatie | Niet nodig: de centrale host maakt de verbindingen zelf, er is geen tweede sprong. Delegatie zou de beveiliging verzwakken zonder iets op te lossen. |
| Een eigen tabel met gebruikers en wachtwoorden | PSBar zou dan zelf wachtwoorden moeten bewaren. AD-groepen geven de rollen, zonder wachtwoorden in PSBar. |
| Een S4U-taak zonder wachtwoord | Een S4U-taak heeft geen netwerkcredentials, dus de remoting naar de verbruikspunten faalt. De gMSA (fase 9) lost het wachtwoordprobleem wel op. |
| `VACUUM INTO` voor de back-up | Bestaat pas sinds SQLite 3.27; de verbruikspunten hebben 3.8.8.3. De Online Backup API werkt overal. |
| Microsoft.Data.Sqlite in plaats van PSSQLite | Niet sneller, en vraagt 8 tot 13 installatiestappen met extra DLL's op elk verbruikspunt. |
| MailKit in plaats van `SmtpClient` | Een externe bibliotheek met afhankelijkheden, terwijl `SmtpClient` volstaat voor een interne SMTP-server. Een kandidaat als er ooit OAuth nodig is. |
| Excel via COM | Vraagt Office op elke server, en laat zonder zorgvuldige opruiming Excel-processen achter. |
| PowerShell Universal of WPF voor het dashboard | PowerShell Universal is een aparte server met een eigen licentie; WPF vraagt XAML en biedt niets wat WinForms hier niet kan. |
| Een zelfstandig HTML-rapport (fase 11) | Voegde weinig toe ten opzichte van het dagrapport per mail en de Excel-export; de tijd ging naar de analyse en de documentatie. |
| Rapportage naar PDF | Stond in het voorstel, maar kwam niet op de roadmap. Een PDF-bibliotheek zou een extra afhankelijkheid zijn. |
| Een automatische rollback in `Install-PSBar` | Faalt een stap na het kopiëren, dan blijft de nieuwe versie staan met status `Failed`. De oude versie blijft wel op de host, en `Install-PSBar` opnieuw uitvoeren is veilig. Een volledige rollback weegt niet op tegen de extra complexiteit. Desired state (fase 8) maakt herstel eenvoudiger. |
