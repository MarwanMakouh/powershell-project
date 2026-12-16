# Handleiding

Per rol: wat je doet en met welke cmdlets. De rollen bouwen op elkaar voort:
een manager mag alles wat een barmedewerker mag, een beheerder alles wat een
manager mag. Welke AD-groep welke rol geeft, staat in `Roles` van de
configuratie (zie [configuratie.md](configuratie.md)).

Elke cmdlet heeft volledige help. Onder **NOTES** staat welke rol nodig is,
op welke host hij werkt en wat hij verandert:

```powershell
Get-Help New-PSBarStockCount -Full
```

```powershell
Get-Help about_PSBar
```

Elke cmdlet die iets wijzigt, ondersteunt `-WhatIf`: dan zie je wat er zou
gebeuren, zonder dat er iets verandert.

## Barmedewerker (rol Teller)

Je werkt op het verbruikspunt zelf. Alles wat je invoert, staat eerst in de
lokale database en gaat 's nachts naar de centrale host. Valt het netwerk
uit, dan werk je gewoon verder.

### Een telling invoeren

Een telling is de getelde hoeveelheid per product op één moment. Ze wordt in
één keer bewaard: is één regel fout, dan wordt niets bewaard en zie je per
regel wat er mis is.

Interactief: PSBar vraagt per actief product de hoeveelheid en toont de
vorige telling. Enter zonder waarde slaat een product over.

```powershell
New-PSBarStockCount -Interactive
```

Uit een CSV-bestand met de kolommen `ProductName` en `Quantity`:

```powershell
Import-Csv .\telling.csv | New-PSBarStockCount
```

Een papieren telling van vroeger, achteraf ingevoerd (tijd in UTC):

```powershell
Import-Csv .\telling-2026-11-20.csv | New-PSBarStockCount -CountedUtc '2026-11-20 21:00'
```

Een product dat je niet telt, krijgt geen 0 maar blijft "niet geteld". 0
betekent uitverkocht.

### Een levering registreren

```powershell
Add-PSBarDelivery -ProductName 'Leffe Blond 33cl' -Quantity 24
```

Uit een CSV-bestand met `ProductName`, `Quantity` en optioneel
`DeliveredUtc`. Elke regel is een aparte levering: een foute regel geeft een
fout, de andere worden bewaard.

```powershell
Import-Csv .\levering.csv | Add-PSBarDelivery
```

Een levering kan je niet verwijderen. Een vergissing wordt rechtgezet door de
volgende telling: de voorraad is altijd de laatste telling plus de
leveringen daarna.

### Opvragen

| Wat | Cmdlet |
|---|---|
| huidige voorraad per product | `Get-PSBarStock` |
| alleen wat onder het minimum zit | `Get-PSBarStock -BelowMinimum` |
| de laatste telling met haar regels | `Get-PSBarStockCount -Last 1 -IncludeLines` |
| de producten van de catalogus | `Get-PSBarProduct -Category Bier` |
| verbruik per dag | `Get-PSBarConsumption` |

Een product dat nog nooit geteld werd, heeft een **lege** voorraad, niet 0:
de voorraad is onbekend.

### Het dashboard: Tellen en Voorraad (versie 1.4.0, vernieuwd in 1.5.0)

Liever klikken dan typen? Start in het startmenu **PSBar Tellen**, of in een
opdrachtvenster met `powershell.exe -NoProfile -Command "Show-PSBarDashboard"`.
Het venster heeft op een verbruikspunt twee tabbladen.

Sinds versie 1.5.0 ziet het venster er zo uit:

- **Links een witte zijbalk.**
  - Bovenaan PSBar.
  - In het midden een knop per tabblad. Het tabblad dat je ziet is
    lichtpaars (indigo). Klik op een andere knop om te wisselen; `Ctrl+Tab`
    werkt ook.
  - Onderaan een rondje met je initialen, je naam, je rol en de computer.
- **Bovenaan een witte balk** met de naam van het tabblad, eronder waar je
  bent, en rechts een **zoekveld**. Typ een deel van een productnaam
  (bijvoorbeeld `cola`) en de tabel toont alleen de producten die erop
  lijken. Maak het veld leeg om alles terug te zien. Elk tabblad onthoudt
  zijn eigen zoektekst.
- **Een balk met kerncijfers**: vier vakken met een gekleurd bolletje en een
  getal.
- **Filterknoppen.** Eén klik filtert; de gekozen knop is zwart.
- **De tabel.** De belangrijkste knop van elk tabblad is indigo: **Opslaan**
  bij Tellen, **Mailen naar verantwoordelijke** bij Bestellen,
  **Synchroniseren nu** bij Status. Een knop die je nu niet kunt gebruiken,
  is grijs.
- **Onderaan een statusbalk** met de computer, je naam, je rol en de laatste
  actie.

**Het venster staat er meteen.**
- Zolang de gegevens laden, staan er grijze balkjes in de vorm van de tabel
  en de cijfers, met een lichte glans die erover schuift. De knoppen zijn dan
  grijs.
- Een tabblad laadt zijn gegevens pas de eerste keer dat je het opent.
- Vernieuwen houdt de tabel zichtbaar; alleen de knoppen worden even grijs.

![Tellen terwijl de gegevens laden (ontwerp van versie 1.5.0)](images/dashboard-laden.png)

![Het tabblad Tellen (ontwerp van versie 1.5.0)](images/dashboard-tellen.png)

**Tellen**

De cijfers bovenaan: **Producten**, **Ingevuld** (geldige aantallen),
**Fout** (rode cellen) en **Laatste telling**. Ingevuld en Fout tellen mee
terwijl je typt.

1. De tabel toont elk actief product, per categorie, met de vorige telling.
   Met de filterknoppen (**Alle**, **Bier**, **Frisdrank**, ...) zie je één
   categorie. Wat je typte in een andere categorie blijft staan en wordt mee
   opgeslagen.
2. Typ het getelde aantal in de gele kolom **Nieuwe telling**. Een product
   dat je niet telt, laat je leeg.
3. Een ongeldig aantal wordt meteen **rood**, en de knop **Opslaan** gaat
   uit. Ongeldig is:
   - een letter;
   - een negatief getal;
   - een getal met een komma.

   Wijs de rode cel aan met de muis: je ziet waarom ze fout is.
4. Klik op **Opslaan**. Je krijgt een bevestiging met het aantal getelde
   producten. De kolom Vorige telling toont daarna je nieuwe telling.

Een levering registreren: klik op **Levering registreren**, kies het product,
vul het aantal in en klik op **Registreren**.

**Voorraad** toont de huidige voorraad per product:
- **rood**: onder het minimum;
- **grijs**: nog nooit geteld, dus de voorraad is onbekend (`?`).

De cijfers bovenaan: **Producten**, **Onder minimum**, **Nooit geteld** en
**Laatste telling**. Klik op de filterknop **Onder minimum** om alleen de
rode regels te zien, en op **Alles** om alles terug te zien. Klik op
**Vernieuwen** na een telling of levering.

Loopt er iets mis, dan krijg je een melding met de reden. De fout staat ook
in het logbestand, zodat de beheerder ze kan terugvinden.

## Manager (rol Manager)

Je werkt op de centrale host. Daar staat de catalogus en daar komen de
gegevens van alle verbruikspunten samen.

### De catalogus

Leveranciers en producten bestaan alleen centraal. Een wijziging bereikt de
verbruikspunten bij de volgende synchronisatie.

| Wat | Cmdlet |
|---|---|
| leverancier toevoegen | `New-PSBarSupplier -Name 'Brouwerij Het Anker' -Email 'orders@hetanker.be' -LeadTimeDays 2 -ReviewDays 7` |
| product toevoegen | `New-PSBarProduct -Name 'Leffe Blond 33cl' -Category Bier -Supplier 'Brouwerij Het Anker' -PackSize 24 -MinStock 48` |
| veel tegelijk uit CSV | `Import-Csv .\products.csv \| New-PSBarProduct` |
| product wijzigen | `Get-PSBarProduct -Name 'Leffe*' \| Set-PSBarProduct -MinStock 24` |
| product verwijderen | `Remove-PSBarProduct -Id $id` |
| opvragen | `Get-PSBarSupplier`, `Get-PSBarProduct -IncludeInactive` |

`LeadTimeDays` is de levertijd, `ReviewDays` de tijd tussen twee bestellingen
bij die leverancier. `PackSize` is het aantal stuks per verpakking,
`MinStock` de veiligheidsvoorraad. Het bestelvoorstel gebruikt ze alle vier.

Een product dat al in een telling of levering voorkomt, wordt niet
verwijderd maar inactief gezet, zodat de geschiedenis klopt. Terug activeren:
`Set-PSBarProduct -Id $id -Active $true`.

### Het verbruik

```powershell
Get-PSBarConsumption -Location 'Cafetaria' -Days 28
```

Elke twee opeenvolgende tellingen vormen een interval:

```
verbruik = vorige telling + leveringen ertussen - huidige telling
```

Het resultaat is per product en locatie het gemiddelde verbruik per dag
(`AvgPerDay`). Een negatief verbruik is een **anomalie**: een vergeten
levering of een telfout. PSBar meldt ze met een waarschuwing en telt ze niet
mee in het gemiddelde. Alle intervallen zien, ook de anomalieën:

```powershell
Get-PSBarConsumption -Location 'Cafetaria' -Detailed | Where-Object IsAnomaly
```

Tel minstens één keer per week; met één telling in de periode is er geen
interval.

### Het bestelvoorstel

```powershell
Get-PSBarOrderProposal
```

Per actief product en locatie:

```
doelvoorraad = AvgPerDay x (LeadTimeDays + ReviewDays) + MinStock
nodig        = doelvoorraad - huidige voorraad, afgerond op hele verpakkingen
```

De voorraad moet volstaan tot de levering na deze bestelling. De kolom
`Reason` zegt waarom: `Consumption`, `BelowMinimum` (dringend), `Sufficient`,
`NoHistory` (nog geen verbruiksgegevens: alleen het minimum wordt bewaakt)
of `Activity` (een geplande activiteit verhoogt de bestelling, zie
hieronder). Een product dat nooit geteld werd of geen leverancier heeft, staat
er niet in; een waarschuwing noemt die producten.

Het voorstel is zo recent als de laatste synchronisatie. Overdag eerst:
`Sync-PSBarData` (vraagt de rol Manager).

Exporteren, één Excel-werkmap met een blad per leverancier, of CSV:

```powershell
Get-PSBarOrderProposal | Export-PSBarOrderProposal -Path C:\PSBar\Bestellingen
```

```powershell
Get-PSBarOrderProposal | Export-PSBarOrderProposal -Format Csv
```

Mailen naar de verantwoordelijke (`Mail.To`), met de werkmap als bijlage:

```powershell
Get-PSBarOrderProposal | Send-PSBarOrderProposal
```

Pas na controle naar de leveranciers zelf. Dat vraagt per leverancier een
bevestiging, want een bestelling bij een ander bedrijf kan je niet
terugdraaien:

```powershell
Get-PSBarOrderProposal | Send-PSBarOrderProposal -ToSupplier
```

Op de dagen in `ProposalDays` maakt de nachtelijke run het voorstel zelf en
stuurt het mee met het dagrapport.

### De activiteitenkalender

Een feest, een familiedag of een examenperiode doet het verbruik stijgen of
dalen. Zet zulke activiteiten in de kalender op de centrale host; het
bestelvoorstel houdt er dan rekening mee.

Eerst de soorten activiteit, elk met een startfactor: 1.5 is de helft meer
dan normaal, 0.6 minder.

```powershell
New-PSBarActivityType -Name 'Feest' -DefaultFactor 2
```

```powershell
New-PSBarActivityType -Name 'Familiedag'
```

Dan de activiteiten. Zonder `-Location` geldt een activiteit voor alle
locaties. Een tijd zonder tijdzone is lokale tijd.

```powershell
New-PSBarActivity -Name 'Kerstfeest' -Type 'Feest' -Start '2026-12-20 14:00' -End '2026-12-20 18:00' -Location 'Cafetaria'
```

Veel tegelijk, uit een CSV-bestand met de kolommen `Name`, `Type`, `Start`,
`End`, `Location` en `Notes` (schrijf datums als `yyyy-MM-dd HH:mm`):

```powershell
Import-Csv .\activiteiten.csv | New-PSBarActivity
```

Of uit een agenda van Outlook of Google Agenda, geëxporteerd als `.ics`. Een
trefwoord in de naam van een afspraak bepaalt het type; afspraken zonder
trefwoord, die al bestaan of herhalend zijn, worden overgeslagen met een
melding:

```powershell
Import-PSBarActivity -IcsPath .\agenda.ics -TypeMapping @{ 'feest' = 'Feest'; 'familiedag' = 'Familiedag' }
```

Opvragen en verwijderen:

```powershell
Get-PSBarActivity -From (Get-Date) -To (Get-Date).AddDays(30)
```

```powershell
Get-PSBarActivity -Location 'Cafetaria' -Type 'Feest' | Remove-PSBarActivity
```

**Hoe PSBar de factoren leert.** Na elke activiteit vergelijkt PSBar het
verbruik per productcategorie in de intervallen met de activiteit en in de
gewone intervallen. Dat gebeurt elke nacht in de stap `Factors`, of met de
hand:

```powershell
Update-PSBarActivityFactor
```

De nieuwe meting telt voor 30 procent mee, de vorige factor voor 70 procent
(`ActivityLearningRate`). Zo stuurt één uitzonderlijk feest de factor niet
helemaal bij. **Tel voor en na de activiteit**, zoals voor en na de shift:
een activiteit in het midden van een lang interval tussen twee tellingen is
niet te meten. Een categorie waarin tijdens de activiteit niets verkocht is,
krijgt ook geen meting: bij een categorie die maar een paar stuks per dag
verkoopt, kan dat toeval zijn, en een factor 0 zou betekenen dat er op zo'n
dag niets nodig is. De factor van die categorie blijft dan zoals hij was.

**De voorspelling.** Per product en locatie, dag per dag: het gemiddelde
verbruik maal de factor van de activiteit op die dag (de hoogste bij twee
activiteiten op één dag):

```powershell
Get-PSBarForecast -Location 'Cafetaria' | Where-Object PlannedActivities
```

Het bestelvoorstel gebruikt die voorspelling. De kolom `PlannedActivities`
noemt de activiteiten in de bestelperiode, `ExpectedConsumption` het
verwachte verbruik. Zonder geplande activiteiten is het voorstel hetzelfde
als voordien.

### Het dashboard: Voorraad en Bestellen (versie 1.4.0)

Start op de centrale host in het startmenu **PSBar Beheer**. Als manager zie
je twee tabbladen: Voorraad en Bestellen.

**Voorraad** werkt zoals op een verbruikspunt, maar:

- met een filterknop per locatie: **Alle**, of één verbruikspunt;
- het vierde cijfer is **Locaties** in plaats van Laatste telling;
- met de knop **+ Nieuw product** (versie 1.5.0).

**Een nieuw product toevoegen**

![Voorraad met het paneel Nieuw product (ontwerp van versie 1.5.0)](images/dashboard-voorraad.png)

1. Klik op **+ Nieuw product**. Rechts schuift een paneel open; de tabel
   blijft zichtbaar.
2. Vul in:
   - **Naam**: 2 tot 60 tekens;
   - **Categorie**: uit `Categories` in de configuratie;
   - **Leverancier**: een leverancier, of `(geen)`;
   - **Stuks per verpakking**: 1 tot 100;
   - **Minimumvoorraad**: 0 tot 1000.
3. Een fout veld wordt lichtrood, met de reden in het rood eronder. Onderaan
   zie je hoe het product in het bestelvoorstel komt.
4. Klik op **Toevoegen**. Die knop is grijs zolang een veld fout is.

Het product komt in de centrale catalogus, via `New-PSBarProduct`, en
verschijnt in de tabel als grijze regel: nog nooit geteld. De verbruikspunten
krijgen het bij de volgende synchronisatie. Lukt het niet, bijvoorbeeld
omdat de naam al bestaat, dan krijg je de reden en blijft het paneel open
met wat je typte. **Annuleren** sluit het paneel zonder iets toe te voegen.

Alleen een manager (of beheerder) op de centrale host ziet deze knop. Een
barmedewerker op een verbruikspunt niet: daar bestaat geen catalogus.

![Het tabblad Bestellen (ontwerp van versie 1.5.0)](images/dashboard-bestellen.png)

**Bestellen** toont het bestelvoorstel van `Get-PSBarOrderProposal`.

- **Ophalen.** Het voorstel wordt opgehaald de eerste keer dat je het
  tabblad opent, en met **Vernieuwen**. Dat gebeurt op de achtergrond: het
  venster blijft werken terwijl het rekent, en de eerste keer staan er grijze
  balkjes waar de tabel komt.
- **Cijfers.** Bovenaan: **Regels**, **Leveranciers**, **Te bestellen
  (stuks)** en **Met activiteit**.
- **Activiteiten.** De kolom **Activiteiten** verschijnt als er activiteiten
  gepland zijn.
- **Waarschuwingen** staan onder de tabel, bijvoorbeeld een product dat nog
  nooit geteld is.
- **Filteren.** Met de keuzelijsten **Leverancier** en **Locatie**, en met
  het zoekveld bovenaan, toon je alleen een deel. Exporteren en mailen
  gebruiken wat je ziet.
- **Exporteren naar Excel.** Je kiest een map, het Excel-bestand komt
  daarin, en de map gaat open.
- **Mailen naar verantwoordelijke.** Eerst zie je naar wie de mail gaat (het
  adres in `Mail.To`). Pas na **Ja** wordt ze verstuurd. Het dashboard mailt
  nooit rechtstreeks naar een leverancier.

## Beheerder (rol Admin)

Je werkt op de centrale host, in PowerShell **als administrator**.

### Uitrol

| Wat | Cmdlet |
|---|---|
| centrale host klaarzetten | `Initialize-PSBarCentral` |
| verbruikspunten installeren of bijwerken | `Install-PSBar` |
| één verbruikspunt opnieuw installeren | `Install-PSBar -ComputerName PSBAR-CAFE -Force` |

Zie [installatie.md](installatie.md) voor de volledige stappen en voor het
toevoegen van een verbruikspunt.

### Synchronisatie

De nachtelijke taak synchroniseert elk verbruikspunt. Meteen synchroniseren:

```powershell
Sync-PSBarData | Format-Table
```

De status per host: `Synced`, `NothingToSync`, `PartiallySynced` (rijen
geweigerd of rondelimiet bereikt), `PendingConfirmation` (centraal bewaard,
bevestiging komt bij de volgende synchronisatie), `Unreachable` of `Failed`.
Geweigerde rijen blijven open op het verbruikspunt en komen terug zodra de
oorzaak weg is, bijvoorbeeld een product dat centraal nog niet bestond.

De geschiedenis:

```powershell
Get-PSBarSyncLog -Last 20
```

```powershell
Get-PSBarSyncLog -Location 'Cafetaria' -Status Failed -Since (Get-Date).AddDays(-7) | Format-List StartedUtc, Message
```

### Status

```powershell
Test-PSBarEndpoint -IncludeCentral | Format-Table HostName, Status, InstalledVersion, LastSyncUtc, TaskState, LastBackupUtc
```

```powershell
Test-PSBarEndpoint | Where-Object Status -ne 'Healthy' | Select-Object HostName, Status, Issues
```

Elke host is `Healthy`, `Warning` of `Unreachable`. Een melding in `Issues`
begint met waar het over gaat:

| Begin | Betekenis |
|---|---|
| `Sync:` | geen geslaagde synchronisatie sinds `StaleSyncHours`, of geweigerde rijen |
| `Task:` | de geplande taak ontbreekt, staat uit of is niet leesbaar |
| `LastRun:` | de laatste run eindigde niet met 0 |
| `Backup:` | nog geen back-up, of de laatste is ouder dan twee dagen |
| `Drift:` | een kritieke afwijking van de gewenste toestand (versie 1.2.0) |

Daarnaast meldt het een verkeerde PSBar-versie, schemaversie of rol, een
ontbrekende database of Event Log-bron, en een klokverschil boven
`ClockSkewThresholdSeconds`.

De kolom `DriftCount` telt hoeveel onderdelen van een verbruikspunt afwijken
van hun gewenste toestand. Alleen een kritieke afwijking maakt de host
`Warning`.

De status van één host, lokaal:

```powershell
Get-PSBarHostStatus
```

### Afwijkingen opsporen en herstellen (versie 1.2.0)

PSBar weet per verbruikspunt hoe het eruit moet zien: de PSBar-versie van de
centrale host, de configuratie die `Install-PSBar` ervoor schrijft, het
databaseschema, de rechten van het serviceaccount, de onderhoudstaak en de
Event Log-bron. Elke afwijking daarvan heet *drift*.

Opsporen; dit verandert niets:

```powershell
Test-PSBarConfiguration
```

Alleen de afwijkingen, met wat verwacht en wat gevonden werd:

```powershell
Test-PSBarConfiguration | Where-Object { $_.InDesiredState -eq $false } | Format-Table HostName, Resource, Severity, Expected, Actual -Wrap
```

Een verbruikspunt zonder afwijkingen geeft één regel met
`InDesiredState = True`. Een onbereikbaar verbruikspunt geeft `Unreachable`,
geen fout. `NotChecked` betekent dat iets niet gelezen kon worden, met de
reden erbij.

Eerst kijken wat herstellen zou doen, dan herstellen:

```powershell
Repair-PSBarEndpoint -WhatIf
```

```powershell
Repair-PSBarEndpoint | Format-Table HostName, Resource, Status, Before, After -Wrap
```

`Repair-PSBarEndpoint` herstelt alleen wat afwijkt, in een vaste volgorde
(eerst de moduleversie), en test daarna opnieuw. Elke afwijking krijgt
`Repaired`, `NotRepaired` (hersteld, maar nog altijd anders) of `Failed` (met
de fout). Een verbruikspunt zonder drift wordt niet aangeraakt: twee keer
herstellen doet de tweede keer niets. Een gewijzigd configuratiebestand
blijft als `.bak` bewaard.

Het dagrapport heeft een sectie **Drift** met de afwijkingen van die nacht.
De nachtelijke run herstelt zelf niets.

### Verbruikspunten uit een AD-groep (versie 1.2.0)

Standaard staan de verbruikspunten in `Endpoints` van de configuratie. Met
een AD-groep is een nieuw verbruikspunt toevoegen genoeg om de computer in de
groep te zetten:

1. Zet in AD de computers in de groep (in het lab: `PSBar-Endpoints`, gemaakt
   door `lab/Initialize-PSBarLabDirectory.ps1`).
2. Vul de beschrijving van elk computerobject in met de naam van de
   barlocatie, bijvoorbeeld `Cafetaria`. Leeg betekent de computernaam.
3. Zet in de configuratie van de centrale host `EndpointSource = 'ADGroup'`
   en, als de groep anders heet, `EndpointGroup`.

Controleren welke verbruikspunten PSBar dan ziet:

```powershell
& (Get-Module PSBar) { Get-PSBarEndpointList } | Format-Table HostName, LocationName, Source
```

Daarna gebruiken alle cmdlets die lijst: `Install-PSBar`, `Sync-PSBarData`,
`Test-PSBarEndpoint`, `Test-PSBarConfiguration`, `Repair-PSBarEndpoint` en
de nachtelijke run. Verandert de beschrijving van een computer, dan wijkt de
configuratie van dat verbruikspunt af: `Repair-PSBarEndpoint` (of
`Install-PSBar -Force`) zet de nieuwe naam erin.

### Het dashboard: Status (versie 1.4.0, vernieuwd in 1.5.0)

In **PSBar Beheer** krijg je als beheerder ook het tabblad **Status**.

![Het tabblad Status (ontwerp van versie 1.5.0)](images/dashboard-status.png)

- **De cijfers** bovenaan: het aantal **Hosts**, en hoeveel er **Healthy**,
  **Warning** en **Unreachable** zijn.
- **De hostlijst** toont `Test-PSBarEndpoint -IncludeCentral` als een witte
  kaart per host (versie 1.5.0). Op elke kaart:
  - de naam, met eronder het soort host en de status (bijvoorbeeld
    `Verbruikspunt - Warning`);
  - de PSBar-versie;
  - de laatste synchronisatie, in je eigen tijd;
  - het aantal afwijkingen (drift);
  - de melding: **rood** bij Unreachable, **oranje** bij Warning, en
    "Alles in orde." bij een gezonde host.

  De problemen staan bovenaan: eerst Unreachable, dan Warning, dan Healthy.
  De filterknop **Problemen** verbergt de gezonde hosts; **Alle** toont ze
  terug.
- **Synchroniseren nu** start `Sync-PSBarData` op de achtergrond. De
  statusbalk toont "Bezig met synchroniseren...". Daarna krijg je per
  verbruikspunt een samenvatting, en de lijst wordt vernieuwd. Een
  verbruikspunt dat uit staat, krijgt `Unreachable`; de andere worden gewoon
  gesynchroniseerd.
- **Drift controleren** toont de afwijkingen in een apart venster. **Herstellen**
  vraagt eerst bevestiging en voert dan `Repair-PSBarEndpoint` uit.
- **Elke 60 seconden vernieuwen** houdt de lijst bij. Haal het vinkje weg om
  dat te stoppen.

Het dashboard opent alleen op het bureaublad van de computer zelf, niet in een
remote sessie: daar is geen scherm. De snelkoppelingen in het startmenu maakt
`Install-PSBar` (**PSBar Tellen** op elk verbruikspunt) en
`Initialize-PSBarCentral` (**PSBar Beheer**). Een verdwenen snelkoppeling is
drift (resource `StartMenuShortcut`), en `Repair-PSBarEndpoint` zet ze terug.
Zonder snelkoppeling:

```powershell
Show-PSBarDashboard
```

### Geplande taken

| Wat | Commando |
|---|---|
| nachtelijke run registreren (centraal) | `Register-PSBarTask -Type DailyRun -Credential (Get-Credential -UserName 'BAR\svc-psbar')` |
| onderhoud registreren | `Register-PSBarTask -Type Maintenance` |
| na een wachtwoordwijziging | `Register-PSBarTask -Type DailyRun -Credential (Get-Credential -UserName 'BAR\svc-psbar') -Force` |
| nachtelijke run als gMSA (versie 1.3.0) | `Set-PSBarConfig -ServiceAccount 'BAR\gmsa-psbar$'`, dan `Register-PSBarTask -Type DailyRun` (zonder `-Credential`) en `Install-PSBar -Force` |
| terug naar `svc-psbar` | `Set-PSBarConfig -ServiceAccount 'BAR\svc-psbar'`, dan `Register-PSBarTask -Type DailyRun -Credential (Get-Credential -UserName 'BAR\svc-psbar')` en `Install-PSBar -Force` |
| nu starten | `Start-ScheduledTask -TaskPath '\PSBar\' -TaskName 'PSBar DailyRun'` |
| verwijderen | `Unregister-PSBarTask -Type DailyRun` |

Met een gMSA (`ServiceAccount` eindigt op `$`) is er geen wachtwoord: een
wachtwoordwijziging vraagt dan niets, want de domeincontrollers vervangen het
wachtwoord zelf. `Test-PSBarEndpoint -IncludeCentral` meldt `ServiceAccount:`
als de centrale host het wachtwoord van de gMSA niet kan ophalen. Hoe je
overschakelt, staat in
[installatie.md](installatie.md#overschakelen-naar-een-gmsa-versie-130).

Het resultaat van de laatste nachtelijke run staat in
`C:\ProgramData\PSBar\runs\last-run.json`, met per stap de status. De stappen
zijn `Sync`, `Factors` (de activiteitsfactoren leren), `Drift` (de
verbruikspunten met hun gewenste toestand vergelijken, versie 1.2.0),
`BelowMinimum`, `Proposal`, `Report` en `RunLog`. Lukt het leren niet, dan
geeft `Factors` een waarschuwing; de rest van de run gaat door. Een afwijking
geeft bij `Drift` ook een waarschuwing. Exitcode
0 is geslaagd, 1 geslaagd met waarschuwingen, 2 mislukt. Met de hand, om te
testen:

```powershell
(Invoke-PSBarScheduledRun).Steps | Format-Table Name, Status, Message -Wrap
```

### Back-up en herstel

De onderhoudstaak maakt elke nacht een back-up op elke host, als
`C:\ProgramData\PSBar\backup\psbar-<jjjjMMdd-HHmmss>.db` (UTC). SQLite maakt
de kopie zelf, zodat ze consistent is, ook als er op dat moment geschreven
wordt. Ze controleert eerst de integriteit van de database: is die niet in orde,
dan maakt ze geen back-up en ruimt ze geen oude op. Back-ups ouder dan
`BackupRetentionDays` verdwijnen, de drie nieuwste blijven altijd.

Met de hand, als administrator:

```powershell
(Invoke-PSBarMaintenance).Steps | Format-Table Name, Status, Message -Wrap
```

Herstellen (rol Admin) vraagt een bevestiging. PSBar maakt eerst een
veiligheidskopie van de huidige database (`...-before-restore.db`), zodat je
het herstel kan terugdraaien:

```powershell
Restore-PSBarDatabase -Latest
```

```powershell
Restore-PSBarDatabase -BackupPath 'C:\ProgramData\PSBar\backup\psbar-20261201-033000.db'
```

Alles wat na de back-up geschreven werd, is daarna weg op die host. Op een
verbruikspunt is dat minder erg dan het lijkt: rijen die al
gesynchroniseerd waren, staan centraal. Rijen die na de back-up
gesynchroniseerd werden, staan na het herstel weer open en worden bij de
volgende synchronisatie opnieuw gestuurd; de centrale host herkent ze aan
hun Id en bewaart ze niet dubbel.

Had de back-up een oudere schemaversie, breng het schema daarna bij:

```powershell
Initialize-PSBarDatabase
```
