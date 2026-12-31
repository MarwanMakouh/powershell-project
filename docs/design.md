# Ontwerpkeuzes

Per technologische keuze: welke alternatieven er waren, of ze getest werden,
wat het resultaat was, wat gekozen werd en waarom. De bronnen staan in
[bronnen.md](bronnen.md); de architectuur die uit deze keuzes volgt, staat in
[architectuur.md](architectuur.md).

**Getest** zegt hoe een alternatief beoordeeld werd:

- een experiment uit [`experiments/`](../experiments/README.md), dat zijn
  meetwaarden als JSON bewaart in `experiments/results/`;
- *afweging, niet gemeten*: beoordeeld op documentatie en op de eisen van het
  project, zonder meting.

**Waar de cijfers vandaan komen.** De resultaten komen uit de
JSON-bestanden in `experiments/results/`, gemeten op 6 december 2026 op één
Windows-machine (Windows NT 10.0.26300, 64 bit), met **Windows PowerShell
5.1.26100.9818** (in de tabellen: **5.1**) en **PowerShell 7.7.0** (**7**).
Een duur in milliseconden geldt alleen voor die machine en die run; vergelijk
de cijfers binnen dezelfde run, niet met andere computers.

> **Niet gemeten:** Microsoft.Data.Sqlite op Windows PowerShell 5.1. Het
> experiment draaide daar zonder `-Install`, dus de provider was niet
> aanwezig. De keuze voor PSSQLite steunt daarom op het aantal
> installatiestappen en op de meting in PowerShell 7.

De eisen die bij elke keuze terugkomen:

- **E1** Werkt op **Windows PowerShell 5.1**, want de code draait via remoting
  op de servers in 5.1.
- **E2** Een verbruikspunt blijft werken **zonder netwerk** naar de centrale
  host.
- **E3** **Geen extra servers of licenties** op de verbruikspunten, en zo weinig
  mogelijk installatie.
- **E4** **Geen gegevensverlies** bij een crash of een verbroken verbinding.
- **E5** **Geen wachtwoorden** in code of configuratie.

## 1. Opslagformaat

| Alternatief | Getest | Resultaat | Gekozen | Reden |
|---|---|---|---|---|
| SQLite | ja: `Compare-StorageFormat.ps1`, twee processen schrijven tegelijk elk 500 records, elk record in een eigen transactie, op 5.1 en 7 | **5.1:** 1000 van 1000 records, **0 verloren**, 0 mislukte schrijfacties, `integrity_check` = ok; 5,4 s en 4,9 s per schrijver. **7:** idem 1000 van 1000, **0 verloren**, ok; 6,3 s en 6,4 s. | **ja** | Eén bestand per host, zonder databaseserver (E2, E3). Transacties: een telling met al haar regels wordt in één keer bewaard of niet (E4). Een tweede schrijver wacht op de vergrendeling in plaats van gegevens te overschrijven (SQLite, z.d.-c); op beide versies ging er niets verloren. SQLite is bedoeld voor precies dit gebruik: een lokale database per toepassing (SQLite, z.d.-b). |
| Eén JSON-bestand | ja: zelfde experiment; elk record: het hele bestand lezen, het record toevoegen, alles terugschrijven, met tot 5 pogingen bij een fout | **5.1:** bestand leesbaar, maar **155 van de 1000 records verloren**: 30 lukten na 5 pogingen niet ("being used by another process"), **125 verdwenen zonder foutmelding**; 631 nieuwe pogingen; 26,3 s en 24,0 s. **7:** **226 verloren**: 36 mislukt, **190 zonder foutmelding**; 472 nieuwe pogingen; 22,1 s en 25,7 s. | nee | De meting toont het probleem op beide versies: de meeste verloren records gaven geen enkele fout. De ene schrijver overschreef het bestand met een versie zonder de records die de andere net had toegevoegd. Een JSON-bestand kan je alleen in zijn geheel lezen en wegschrijven; er zijn geen transacties, geen indexen en geen vreemde sleutels. Het was ook vier tot vijf keer trager. |
| MySQL | afweging, niet gemeten | – | nee | Een databaseserver per verbruikspunt is installatie, updates en beheer op elke locatie (E3). Eén centrale MySQL-server waar de verbruikspunten rechtstreeks in schrijven, werkt niet zonder netwerk (E2). PowerShell heeft er bovendien een aparte provider voor nodig, MySQL Connector/NET (Oracle, z.d.). |

## 2. SQLite-provider

| Alternatief | Getest | Resultaat | Gekozen | Reden |
|---|---|---|---|---|
| PSSQLite | ja: `Compare-SqliteProvider.ps1`, 5000 inserts met parameters in één transactie; op 5.1 één run, op 7 twee runs | Werkt op 5.1 (SQLite 3.8.8.3) en op 7 (SQLite 3.30.1). Met `Invoke-SqliteQuery` per rij: **5.1:** 8082 ms (619 inserts/s); **7:** 7564 ms en 2159 ms (661 en 2316 inserts/s). Dezelfde provider (System.Data.SQLite) rechtstreeks, met één voorbereid commando: **5.1:** 79 ms (63 291/s); **7:** 167 ms en 114 ms (29 940 en 43 860/s). Installatiestappen: 2. | **ja** | Eén `Import-Module`, met cmdlets en parameters (`-SqlParameters`) (Frame, z.d.). Werkt op 5.1 en 7 (E1): de tests in de CI gebruiken het op beide. MIT-licentie, dus PSBar mag het meeleveren in `PSBar/vendor`, en `Install-PSBar` kopieert het mee naar elk verbruikspunt (E3). Nadeel: onder 5.1 laadt het SQLite 3.8.8.3, zonder upsert en zonder `VACUUM INTO`; PSBar gebruikt die daarom niet (zie [SQLite-versies op 5.1 en 7](#sqlite-versies-op-51-en-7)). De cmdlet kost tijd: per aanroep 0,4 tot 1,6 ms. Voor PSBar volstaat dat, want een telling heeft enkele tientallen regels en een synchronisatie hoogstens `SyncBatchSize` rijen. Moet het ooit sneller, dan kan het met dezelfde provider, zonder een andere te installeren. |
| Microsoft.Data.Sqlite | ja op 7, met `-Install` (tweede run); nee op 5.1: daar draaide het zonder `-Install` | **7:** werkt, met een eigen SQLite **3.41.2**; 151 ms (33 113 inserts/s), in dezelfde run als PSSQLite rechtstreeks (114 ms). Installatiestappen: **8 op 7**, 13 op 5.1. **5.1:** niet gemeten. | nee | Niet sneller: in dezelfde run deed het er 1,3 keer langer over dan System.Data.SQLite rechtstreeks, dus van dezelfde orde. Het heeft wel een veel nieuwere SQLite (3.41.2), maar PSBar heeft die functies niet nodig. Het is geen PowerShell-module maar een .NET-bibliotheek (Microsoft, z.d.-v): vijf NuGet-pakketten en een native `e_sqlite3.dll`, en onder 5.1 nog vier pakketten van .NET Standard en een eigen `AssemblyResolve`, omdat `powershell.exe` geen binding redirects heeft. Dat moet allemaal mee naar elk verbruikspunt (E3). Geen cmdlets: elke query wordt ADO.NET-code. |

**De metingen variëren per run; de verhoudingen zijn het betrouwbaarste
resultaat.** Dezelfde meting op dezelfde machine gaf op PowerShell 7 de eerste
keer 7564 ms en de tweede keer 2159 ms voor `Invoke-SqliteQuery`: een
verschil van een factor 3,5. De eerste run van een proces is trager omdat .NET
de assemblies dan nog laadt en compileert, en andere programma's of de schijf
spelen mee. Vergelijk daarom alleen cijfers uit dezelfde run:

| Verhouding, binnen dezelfde run | 5.1 | 7, run 1 | 7, run 2 |
|---|---|---|---|
| `Invoke-SqliteQuery` per rij tegenover System.Data.SQLite rechtstreeks | 102 keer trager | 45 keer trager | 19 keer trager |
| Microsoft.Data.Sqlite tegenover System.Data.SQLite rechtstreeks | niet gemeten | niet gemeten | 1,3 keer trager |

Ook de verhoudingen schommelen, maar de conclusie blijft in elke run gelijk:
de cmdlet is één tot twee grootteordes trager dan de provider zelf, en de twee
providers zijn even snel. De keuze hangt dus af van installatie en
eenvoud, niet van snelheid.

## 3. Synchronisatiemodel

| Alternatief | Getest | Resultaat | Gekozen | Reden |
|---|---|---|---|---|
| Gedeelde database | afweging, niet gemeten | – | nee | Alle verbruikspunten schrijven rechtstreeks in één centrale database. Zonder netwerk kan een verbruikspunt niets bewaren (E2). Een SQLite-bestand op een netwerkshare is bovendien onveilig: de vergrendeling werkt daar niet betrouwbaar (SQLite, z.d.-d). |
| Bestand kopiëren | afweging, niet gemeten | – | nee | Het hele databasebestand van het verbruikspunt naar de centrale host kopiëren. Een kopie van een open database kan beschadigd zijn (zie keuze 4), elke keer gaat het hele bestand over het netwerk, en de centrale host moet dan nog steeds rij per rij uitzoeken wat nieuw is. Er is geen bevestiging per rij, dus na een crash weet niemand wat al verwerkt is (E4). |
| Rijgewijs samenvoegen | afweging, niet gemeten | – | **ja** | Alleen de open rijen gaan over, gevonden met een partiële index (SQLite, z.d.-f). De centrale host bewaart ze in één transactie en slaat met `INSERT OR IGNORE` over wat ze al heeft (SQLite, z.d.-e); het verbruikspunt markeert pas na die bevestiging. Daardoor is synchroniseren idempotent en overleeft het een crash in elke stap (E4); de tabel in [architectuur.md](architectuur.md) loopt elke stap af. De unit tests en de Lab-test "gives no duplicates when it synchronizes twice" controleren het. |

## 4. Back-up

| Alternatief | Getest | Resultaat | Gekozen | Reden |
|---|---|---|---|---|
| `Copy-Item` | ja: `Compare-BackupMethod.ps1`, 20 keer een kopie terwijl een tweede proces schrijft, elke kopie gecontroleerd met `PRAGMA integrity_check`, op 5.1 en 7 | **5.1:** 20 van 20 in orde; gemiddeld 6 ms. **7:** **16 van 20 in orde, 4 kapot**: 3 kopieën konden niet gelezen worden, 1 opende maar faalde `integrity_check` ("freelist leaf count too big", "invalid page number"); gemiddeld 11 ms. | nee | Op 5.1 gaf `Copy-Item` toevallig geen kapotte kopie, op 7 was één op vijf kopieën kapot. Of een kopie kapot is, hangt ervan af of ze midden in een transactie valt; dat is precies wat de SQLite-documentatie beschrijft (SQLite, z.d.-d). Een back-up die meestal goed is, is geen back-up waarop je kan rekenen. |
| `VACUUM INTO` | ja: zelfde experiment | **5.1:** niet ondersteund (SQLite 3.8.8.3). **7:** 20 van 20 in orde; gemiddeld 69 ms. | nee | Geeft een consistente, gecomprimeerde kopie (SQLite, z.d.-i), en was op 7 het snelst van de veilige methodes. Maar het bestaat pas sinds SQLite 3.27 (SQLite, 2019), en de verbruikspunten en de geplande taken draaien in Windows PowerShell 5.1, met SQLite 3.8.8.3. Eerder gebruikte PSBar het onder PowerShell 7 en de Backup API onder 5.1; dat betekende twee paden, die elk maar op één shell getest werden, terwijl het pad met `VACUUM INTO` in productie nooit draaide. |
| Online Backup API | ja: zelfde experiment | **5.1:** 20 van 20 in orde; gemiddeld 102 ms. **7:** 20 van 20 in orde; gemiddeld 98 ms. | **ja** | `SQLiteConnection.BackupDatabase` kopieert de pagina's onder een vergrendeling en geeft een consistente kopie (SQLite, z.d.-h): 40 van 40 in orde, op beide versies. Werkt op elke SQLite-versie, dus dezelfde code op 5.1 en op 7, en de tests op beide controleren ze. Trager dan `Copy-Item` (ongeveer 100 ms tegenover 6 tot 11 ms), omdat het wacht op de vergrendeling, maar voor een nachtelijke back-up maakt dat niet uit. `Restore-PSBarDatabase` gebruikt dezelfde API om terug te zetten. |

### SQLite-versies op 5.1 en 7

De meegeleverde PSSQLite 1.1.0 laadt per PowerShell-editie een andere build
van System.Data.SQLite, met een andere SQLite. Het experiment
`Compare-SqliteProvider.ps1` mat 3.8.8.3 op 5.1 en 3.30.1 op 7 (en 3.41.2 in
Microsoft.Data.Sqlite, dat zijn eigen SQLite meebrengt); de test
`Tests/Integration/SqliteCompatibility.Tests.ps1` controleert beide versies in
elke CI-run.

| | Windows PowerShell 5.1 | PowerShell 7 |
|---|---|---|
| System.Data.SQLite | 1.0.96 (.NET Framework) | 1.0.112 (.NET Core) |
| SQLite | **3.8.8.3** (2015) | **3.30.1** (2019) |
| Waar | elk verbruikspunt, de geplande taken (`powershell.exe`) | de tests in de CI, met de hand in `pwsh` |

De verbruikspunten bepalen dus wat PSBar mag gebruiken: alles moet werken op
SQLite 3.8.8.3. Wat de module daarom **niet** gebruikt, met de versie die het
nodig heeft en wat PSBar in de plaats doet:

| SQL | Vanaf SQLite | Wat PSBar doet |
|---|---|---|
| `INSERT ... ON CONFLICT DO UPDATE` (upsert) | 3.24 (SQLite, z.d.-g) | `Invoke-PSBarUpsert`: een `SELECT` en dan een `INSERT` of een `UPDATE`, binnen de transactie. Werd eerst wel gebruikt en faalde op 5.1 met `near "ON": syntax error`. |
| `VACUUM INTO` | 3.27 (SQLite, 2019) | de Online Backup API, op elke versie |
| window functions (`OVER (...)`), `RENAME COLUMN` | 3.25 | niet nodig; een kolom hernoemen gebeurt door de tabel opnieuw op te bouwen (migratie 004; SQLite, z.d.-a) |
| `NULLS FIRST`, `FILTER (WHERE ...)` | 3.30 | niet nodig |
| `RETURNING`, `DROP COLUMN` | 3.35 | niet nodig |

Wat de module **wel** gebruikt, bestaat al in 3.8.8: partiële indexen (sinds
3.8.0; SQLite, z.d.-f), `INSERT OR IGNORE` (SQLite, z.d.-e), `BEGIN IMMEDIATE`,
`ALTER TABLE ... ADD COLUMN` en `RENAME TO`, `COLLATE NOCASE`, `changes()`, `LIMIT`
met een parameter, subqueries, en de PRAGMA's `foreign_keys`, `busy_timeout`
en `integrity_check`. De test voert elk daarvan uit op de aanwezige versie en
faalt als de SQL van de module syntaxis bevat die nieuwer is dan 3.8.8.3.

## 5. Remotingtransport

| Alternatief | Getest | Resultaat | Gekozen | Reden |
|---|---|---|---|---|
| WinRM | afweging, niet gemeten | – | **ja** | Staat standaard aan op Windows Server en gebruikt in het domein Kerberos, zonder extra installatie (E3) (Microsoft, z.d.-c). Werkt in Windows PowerShell 5.1 (E1), met `Invoke-Command` op veel hosts tegelijk en `Copy-Item -ToSession` voor de uitrol (Microsoft, z.d.-o, z.d.-g). Het rechtenmodel steunt erop: de AD-groepen van de gebruiker gaan mee in het Kerberos-token. |
| SSH | afweging, niet gemeten | – | nee | Remoting over SSH bestaat alleen in PowerShell 6 en nieuwer, niet in Windows PowerShell 5.1 (Microsoft, z.d.-x), dus het voldoet niet aan E1. Het vraagt ook een OpenSSH-server en sleutelbeheer op elke host. |

## 6. Autorisatie

| Alternatief | Getest | Resultaat | Gekozen | Reden |
|---|---|---|---|---|
| AD-groepen | afweging, niet gemeten | – | **ja** | Eén plaats voor alle hosts: wie in `PSBar-Managers` zit, is Manager op elk verbruikspunt. De groepen zitten in het Windows-token, ook via remoting met Kerberos (Microsoft, z.d.-p), dus PSBar hoeft zelf geen wachtwoorden te kennen (E5). Een beheerder gebruikt de gewone AD-hulpmiddelen (Microsoft, z.d.-d). |
| Lokale groepen | afweging, niet gemeten | – | nee | Per host beheren: een nieuwe barmedewerker moet op elk verbruikspunt apart toegevoegd worden, en de hosts lopen uit elkaar. Bij een nieuw verbruikspunt moeten alle groepen opnieuw gemaakt worden. |
| Eigen tabel met gebruikers | afweging, niet gemeten | – | nee | PSBar zou zelf identiteiten en wachtwoorden moeten bewaren en beveiligen (E5), en die tabel zou ook gesynchroniseerd moeten worden. Een gebruiker die het domein verlaat, blijft in PSBar bestaan tot iemand hem ook daar verwijdert. |

## 7. Account voor de geplande taak

| Alternatief | Getest | Resultaat | Gekozen | Reden |
|---|---|---|---|---|
| S4U | afweging, niet gemeten | – | nee | Er is geen wachtwoord nodig, maar een S4U-sessie heeft geen netwerkcredentials (Microsoft, z.d.-w, z.d.-ah). De nachtelijke run moet via remoting naar de verbruikspunten, dus dat faalt. |
| Opgeslagen wachtwoord | afweging, niet gemeten | – | **ja** | Task Scheduler bewaart het wachtwoord zelf en geeft de taak een volwaardige aanmelding met netwerkcredentials; PSBar schrijft het nergens weg (E5). Het account heeft het recht "Log on as a batch job" nodig (Microsoft, z.d.-r). Zonder dat recht startte de taak in het lab niet (0x80070569); `Register-PSBarTask` geeft het nu met `secedit` (Microsoft, z.d.-ag). Na een wachtwoordwijziging: `Register-PSBarTask -Force`. In het lab draait de Lab-test van `DailyRun` hiermee groen. |
| gMSA | afweging, niet gemeten | – | nee, nog niet | AD beheert en wijzigt het wachtwoord automatisch, zodat niemand het kent (Microsoft, z.d.-l). Het vraagt wel een KDS-rootsleutel in het domein en een installatie van het account op elke host die het gebruikt. Een logische volgende stap, maar buiten de scope van deze versie. |

Vanaf versie 1.3.0 kan de nachtelijke run ook als gMSA draaien; zie
[17. svc-psbar of een gMSA](#17-svc-psbar-of-een-gmsa-versie-130). Het
opgeslagen wachtwoord blijft werken en blijft de standaard.

## 8. Mail

| Alternatief | Getest | Resultaat | Gekozen | Reden |
|---|---|---|---|---|
| `Send-MailMessage` | ja: `Compare-MailMethod.ps1`, 5 mails naar een SMTP-testserver op 127.0.0.1, op 5.1 en 7 | Via SMTP: 5 van 5 aangekomen op beide versies (5.1: 64 ms, 7: 191 ms). **5.1:** geen waarschuwing. **7:** bij elke aanroep de waarschuwing "The command 'Send-MailMessage' is obsolete. This cmdlet does not guarantee secure connections to SMTP servers.", en de cmdlet draagt een `[Obsolete]`-attribuut. Naar een pickup-map: op beide **niet mogelijk**, de cmdlet heeft er geen parameter voor. | nee | De meting bevestigt de documentatie: PowerShell 7 markeert de cmdlet als verouderd, omdat ze geen veilige verbinding met de SMTP-server garandeert (Microsoft, z.d.-ai). Ze heeft geen parameter om een mail als bestand weg te schrijven, dus testen en demo's vragen altijd een SMTP-server. |
| `System.Net.Mail.SmtpClient` | ja: zelfde experiment, via SMTP en met `SpecifiedPickupDirectory` | Via SMTP: 5 van 5 op beide (5.1: 148 ms, 7: 118 ms). Naar een pickup-map: 5 van 5 `.eml`-bestanden (5.1: 28 ms, 7: 12 ms). Op beide **geen waarschuwing** en geen `[Obsolete]`-attribuut. | **ja** | Zit in .NET Framework en in .NET, dus werkt zonder installatie op 5.1 en 7 (E1, E3) (Microsoft, z.d.-aj). Met `PickupDirectory` schrijft het elke mail als `.eml`-bestand: zo testen het lab en de demo zonder mailserver (Lab-test "writes an .eml file with Send-PSBarOrderProposal and PickupDirectory"). Microsoft raadt de klasse af voor nieuwe toepassingen omdat ze moderne protocollen niet ondersteunt; voor een gewone interne SMTP-server volstaat ze. |
| MailKit | afweging, niet gemeten | – | nee | De bibliotheek die Microsoft aanraadt in plaats van `SmtpClient` (Stedfast, z.d.). Het is een externe .NET-bibliotheek met MimeKit als afhankelijkheid: dezelfde extra DLL's en installatiestappen als bij Microsoft.Data.Sqlite (keuze 2, E3). Een kandidaat als PSBar ooit OAuth of een externe mailprovider nodig heeft. |

## 9. Excel

| Alternatief | Getest | Resultaat | Gekozen | Reden |
|---|---|---|---|---|
| ImportExcel | ja: `Compare-ExcelExport.ps1`, dezelfde tabel van 1000 rijen en 8 kolommen naar `.xlsx`, op 5.1 en 7 | Werkt zonder Office (ImportExcel 7.8.10). **5.1:** 1063 ms; **7:** 857 ms. Ongeveer 36 kB, 0 achtergebleven Excel-processen. (De eerste run op 7 vond ImportExcel niet: PowerShell 7 zag de module niet in zijn modulepaden. De tweede run, na `Install-Module`, telt.) | **ja** | Schrijft het `.xlsx`-bestand zelf, zonder Excel (Finke, z.d.), dus ook op een server zonder Office. Alleen de export heeft het nodig: zonder ImportExcel schrijft PSBar CSV in UTF-8 met BOM, met een duidelijke melding. De eerste run op 7 toont waarom die terugval nodig is. |
| Excel via COM | ja: zelfde experiment, met Excel 16.0, met en zonder `ReleaseComObject` | Alleen `Quit()`: **5.1:** 953 ms, **7:** 321 ms; op beide **1 achtergebleven `EXCEL.EXE`**, ook in de eerste run op 7. Met `ReleaseComObject`: **5.1:** 543 ms, **7:** 318 ms; 0 achtergebleven. Ongeveer 48 kB. | nee | COM was op beide versies sneller dan ImportExcel, maar vraagt een geïnstalleerde en gelicentieerde Excel op elke server, en Microsoft raadt automatisering van Office in een dienst of geplande taak af (Microsoft, z.d.-f). De meting toont het andere risico: zonder zorgvuldige opruiming bleef er in elke run een `EXCEL.EXE` achter, bij een nachtelijke taak elke nacht één meer. Een halve seconde verschil weegt daar niet tegen op. |

## 10. Dashboard

| Alternatief | Getest | Resultaat | Gekozen | Reden |
|---|---|---|---|---|
| WinForms | afweging, niet gemeten | – | nee | Een venster moet op een bureaublad draaien, en de servers draaien zonder aanmelding. Het zou een tweede programma naast de module zijn, met eigen code voor de lay-out (Microsoft, z.d.-am). |
| PowerShell Universal | afweging, niet gemeten | – | nee | Een webdashboard in PowerShell (Ironman Software, z.d.), maar het is een aparte server met een eigen installatie en licentie voor de betalende functies (E3). |
| WPF | afweging, niet gemeten | – | nee | Zelfde bezwaar als WinForms: een desktopvenster, nu met XAML (Microsoft, z.d.-an). |
| Geen dashboard: console en dagrapport | afweging, niet gemeten | – | **ja** | De status komt uit `Test-PSBarEndpoint` en `Get-PSBarHostStatus`, met eigen tabelweergaven in `PSBar.Format.ps1xml`, en elke nacht als dagrapport per mail. Objecten op de pijplijn laten zich filteren, sorteren en exporteren met gewone PowerShell. Een dashboard kan later bovenop dezelfde cmdlets gebouwd worden. |

Dat was de keuze voor het MVP. In versie 1.4.0 kwam het dashboard er toch,
bovenop dezelfde cmdlets: zie
[18. Het dashboard](#18-het-dashboard-versie-140).

## 11. Testen

| Alternatief | Getest | Resultaat | Gekozen | Reden |
|---|---|---|---|---|
| Pester | afweging, niet gemeten | – | **ja** | Het standaard testframework voor PowerShell (Pester, z.d.-c). Met mocks worden remoting, Task Scheduler en AD vervangen, zodat de unit tests zonder lab draaien (Pester, z.d.-b). Code coverage zit erin (Pester, z.d.-a). In de CI op 5.1 en 7 (versie 1.5.2): 807 tests en een coverage van 80 %. De 34 Lab-tests met de tag `Lab` draaien in het echte lab. |

De CI draait in GitHub Actions (GitHub, z.d.). PSScriptAnalyzer (Microsoft,
z.d.-aa) controleert daar ook de code tegen de regels en
aanbevelingen van Microsoft (Microsoft, z.d.-ab).

## 12. Verbruiksvoorspelling bij activiteiten (versie 1.1.0)

| Alternatief | Getest | Resultaat | Gekozen | Reden |
|---|---|---|---|---|
| Vast gemiddelde (zoals in 1.0.0) | afweging, niet gemeten | – | nee | Het gemiddelde van 28 dagen ziet een komend feest niet. Na het feest trekt dat ene drukke interval het gemiddelde wekenlang omhoog. Precies het probleem uit het voorstel: bij activiteiten ontstaan tekorten. |
| Gewoon gemiddelde van alle gemeten factoren | afweging, niet gemeten | – | nee | Elke activiteit telt even zwaar, ook een van lang geleden. Verandert het publiek of het aanbod, dan volgt de factor heel traag. Alle metingen moeten bewaard worden. |
| Exponentiële afvlakking | afweging, niet gemeten; de rekenregel is getest met vaste getallen (oude factor 2, meting 3, α 0.3 geeft 2.3) | – | **ja** | Eén getal per type en categorie volstaat: `α x meting + (1 - α) x oude factor`. Recente activiteiten wegen zwaarder, oudere steeds minder, en één uitzonderlijk feest stuurt de factor maar voor 30 procent bij. α is instelbaar (`ActivityLearningRate`). Eenvoudig uit te leggen aan een verantwoordelijke en zonder extra afhankelijkheid. |
| Regressie of machine learning | afweging, niet gemeten | – | nee | Vraagt veel meer historiek dan een cafetaria met een handvol activiteiten per jaar heeft, en een bibliotheek die PowerShell 5.1 niet zelf heeft. Het resultaat is moeilijker te verantwoorden dan één factor. |

**De factor per productcategorie**, niet per product: per product zijn er te weinig activiteiten om iets te leren, en een feest doet bier en frisdrank stijgen, niet één bepaald bier. **Een interval telt als activiteitsinterval** als de activiteit minstens de helft ervan overlapt: zo meet het vooral de activiteit, en dat werkt als er voor en na de shift geteld wordt.

## 13. Activiteiten invoeren (versie 1.1.0)

| Alternatief | Getest | Resultaat | Gekozen | Reden |
|---|---|---|---|---|
| Met de hand (`New-PSBarActivity`) | afweging, niet gemeten | – | **ja** | Altijd mogelijk, ook zonder agenda. Met pijplijnondersteuning, dus ook uit een CSV-bestand. |
| Import uit iCalendar (`.ics`) | afweging, niet gemeten; de lezer is getest met een bestand met een afgebroken regel, een hele-dag-afspraak, een tijdzone en een afspraak zonder trefwoord | – | **ja** | De activiteiten staan meestal al in een agenda. Outlook en Google Agenda exporteren `.ics`, een open standaard (RFC 5545), zonder account of netwerkverbinding. Een trefwoord per type koppelt een afspraak aan een activiteitstype. |
| Rechtstreeks uit Exchange of Google (API) | afweging, niet gemeten | – | nee | Vraagt een app-registratie, credentials met rechten op de agenda en een netwerkverbinding naar een clouddienst, en een aparte module. Voor een handvol activiteiten per maand weegt dat niet op tegen een export. |

## 14. Meerdere activiteiten op één dag (versie 1.1.0)

| Alternatief | Getest | Resultaat | Gekozen | Reden |
|---|---|---|---|---|
| De hoogste factor | afweging, niet gemeten; getest met twee activiteiten op dezelfde dag | – | **ja** | Twee activiteiten op dezelfde dag trekken grotendeels hetzelfde publiek. Het verbruik vermenigvuldigt zich niet. De hoogste factor is een veilige bovengrens. |
| Het product van de factoren | afweging, niet gemeten | – | nee | Een feest (x2) en een familiedag (x2) zouden x4 geven: een overschatting, en dus te veel voorraad. |
| De som van de verhogingen | afweging, niet gemeten | – | nee | Feest en familiedag gaven 1 + 1 + 1 = x3. Minder extreem, maar nog altijd de aanname dat het publiek van beide verschillend is. |

## 15. Driftdetectie en herstel (versie 1.2.0)

Een verbruikspunt kan na de installatie afwijken: een taak die iemand
uitzette, een configuratiebestand dat met de hand aangepast werd, een
Event Log-bron die verdween. `Test-PSBarEndpoint` meldde dat, maar herstelde
niets, en `Install-PSBar` doet niets op een host met de juiste versie.

| Alternatief | Getest | Resultaat | Gekozen | Reden |
|---|---|---|---|---|
| PowerShell DSC (Microsoft, z.d.-z) | afweging, niet gemeten | – | nee | Het idee is hetzelfde (Get, Test, Set per resource) en PSBar neemt het over. Maar DSC 1.1 in Windows PowerShell 5.1 vraagt per verbruikspunt een ingestelde Local Configuration Manager, configuraties die eerst naar MOF-bestanden gecompileerd worden, en eigen resources die als aparte module op elke host geïnstalleerd moeten worden. Voor zes eigen controles is dat meer opzet dan de controles zelf. De opvolgers van DSC werken anders dan de versie in 5.1, dus ook dat leren zou niet blijven gelden. |
| Group Policy (Microsoft, z.d.-m) | afweging, niet gemeten | – | nee | Sterk voor instellingen van Windows zelf: registersleutels, groepslidmaatschap, maprechten, ook een geplande taak. Maar het kent PSBar niet: het schema van de database, de gegenereerde configuratie met de LocationId van elke locatie en de juiste moduleversie vallen erbuiten. Het meldt een afwijking ook niet terug aan de centrale host, en een GPO staat niet in de repository: niet te testen met Pester en niet mee te versioneren met de code. |
| Een eigen resourcecontract in PSBar | unittests per resource en voor de motor; labtest `Tests/Lab/DesiredState.Lab.Tests.ps1` (taak en Event Log-bron verwijderen, opsporen, herstellen, nog eens herstellen) | Labtest geslaagd (5 van 5, 2026-12-11, op PSBAR-CENTRAL tegen PSBAR-CAFE): de verwijderde onderhoudstaak en Event Log-bron kwamen terug als twee drifts (MaintenanceTask en EventLogSource, beide Warning), `Repair-PSBarEndpoint` herstelde ze, een tweede herstel deed niets (idempotent), en `Test-PSBarEndpoint` meldde geen drift meer. Daarna gaf `Test-PSBarConfiguration` voor PSBAR-CAFE en PSBAR-AFD1 allebei InDesiredState True. Hele labtest: 101 s, waarvan 30 s voor `Test-PSBarEndpoint`. | **ja** | Hetzelfde patroon als DSC, maar zonder extra infrastructuur: de resources reizen mee met de module, werken via de remoting die PSBar al gebruikt, en kennen de PSBar-onderdelen (versie, schema, configuratie). Elke resource is één bestand met hetzelfde contract, dus een nieuwe controle vraagt geen wijziging aan de motor. De afwijkingen komen in `Test-PSBarEndpoint` en in het dagrapport. |

**Group Policy en PSBar sluiten elkaar niet uit.** Een organisatie die haar
servers al met GPO's beheert, kan bijvoorbeeld het lidmaatschap van Remote
Management Users daar regelen. De resource ServiceAccountAccess ziet dan geen
drift en doet niets.

**Waar wat draait.** Get leest op het verbruikspunt, als tekst verstuurd met
`Invoke-Command`, zonder de functies van de module. Test en Report vergelijken
op de centrale host, waar de gewenste en de werkelijke toestand samenkomen.
Een Get die iets niet mag lezen, meldt dat (Unknown) en wordt geen drift: zo
geeft de nachtelijke run, die als serviceaccount zonder beheerrechten draait,
geen valse meldingen over de onderhoudstaak van SYSTEM.

## 16. Verbruikspunten ontdekken (versie 1.2.0)

| Alternatief | Getest | Resultaat | Gekozen | Reden |
|---|---|---|---|---|
| De lijst `Endpoints` in de configuratie (zoals in 1.0.0) | in gebruik sinds 0.1.0 | – | **ja, standaard** | Werkt zonder AD-rechten en zonder netwerk naar een domeincontroller. Bestaande installaties blijven ongewijzigd werken (`EndpointSource = 'Config'`). Een nieuw verbruikspunt vraagt wel een aanpassing in het bestand. |
| `Get-ADGroupMember` uit de ActiveDirectory-module (Microsoft, z.d.-k) | afweging, niet gemeten | – | nee | Vraagt RSAT op de centrale host en Active Directory Web Services op de domeincontroller. Het geeft per lid onder meer naam en SID, maar niet de beschrijving: die vraagt per computer nog een `Get-ADComputer`. In de unittests moet de module er zijn om ze te kunnen mocken. |
| `[adsisearcher]`, een DirectorySearcher (Microsoft, z.d.-h) | getest met unittests (gemockte zoekopdracht, escaping, geneste groep, groep niet gevonden) | – | **ja, met `EndpointSource = 'ADGroup'`** | Zit in .NET op Windows, dus geen RSAT. Eén LDAP-zoekopdracht geeft alle computers van de groep, ook via geneste groepen (de regel LDAP_MATCHING_RULE_IN_CHAIN, Microsoft, z.d.-af), samen met hun beschrijving. De aanroep zit in één kleine functie (`Find-PSBarDirectoryEntry`) die de tests mocken. |

**De LDAP-filter is invoer van buiten.** De groepsnaam moet aan een strikt
patroon voldoen, en elke waarde in een filter wordt geëscapet volgens
RFC 4515 (Smith, 2006): `\`, `*`, `(`, `)` en NUL worden `\5c`, `\2a`, `\28`,
`\29` en `\00`. Zo kan een naam de filter niet openbreken, net zoals
geparametriseerde SQL dat voor de database doet.

## 17. svc-psbar of een gMSA (versie 1.3.0)

Sinds versie 1.0.0 draait de nachtelijke run als `svc-psbar`, met een
wachtwoord dat Task Scheduler bewaart (keuze 7). Versie 1.3.0 laat ook een
group managed service account (gMSA) toe: `ServiceAccount = 'BAR\gmsa-psbar$'`.
Aan de `$` op het einde herkent PSBar een gMSA.

| | `svc-psbar` (gewoon account) | `gmsa-psbar$` (gMSA) |
|---|---|---|
| Wachtwoord | Een mens kiest het en typt het bij `Register-PSBarTask -Credential`; Task Scheduler bewaart het | Niemand kent het: de domeincontrollers maken het en vervangen het zelf, standaard elke 30 dagen (Microsoft, z.d.-l) |
| Na een wachtwoordwijziging | De taak start niet meer tot iemand `Register-PSBarTask -Force` uitvoert met het nieuwe wachtwoord | Niets te doen: Windows haalt het nieuwe wachtwoord zelf op |
| Wie mag het account gebruiken | Iedereen die het wachtwoord kent, op elke computer | Alleen de computers in `PrincipalsAllowedToRetrieveManagedPassword`, hier alleen PSBAR-CENTRAL |
| Interactief aanmelden | Kan, met het wachtwoord | Kan niet: een gMSA is alleen voor diensten en taken |
| Vereisten in het domein | Geen | Een KDS-rootsleutel en een domeincontroller die gMSA's kent (Windows Server 2012 of nieuwer); de module ActiveDirectory en `Install-ADServiceAccount` op de centrale host |
| Taak in Task Scheduler | `-User` en `-Password`, LogonType Password | Een principal met LogonType Password, zonder wachtwoord |
| Recht "Log on as a batch job" | Nodig, `Register-PSBarTask` geeft het | Ook nodig, met dezelfde functie |
| Rechten op de verbruikspunten en mappen | Remote Management Users en Modify | Hetzelfde; een gMSA wordt via zijn SID toegevoegd |
| Een eigen credential met `Save-PSBarCredential` (bijvoorbeeld `Mail.CredentialName`) | Kan: start PowerShell als `svc-psbar` en sla ze op (DPAPI per gebruiker) | Kan niet op die manier: zonder wachtwoord start niemand een PowerShell-venster als de gMSA. Gebruik een SMTP-server zonder aanmelding, of blijf bij `svc-psbar` |
| Controle | `Test-PSBarEndpoint -IncludeCentral` ziet een taak die niet start | Daarbovenop `Test-ADServiceAccount`: kan de centrale host het wachtwoord ophalen? |
| Getest | Lab-test `Scheduling.Lab.Tests.ps1` | Unittests `Gmsa.Tests.ps1`; labtest `Tests/Lab/Gmsa.Lab.Tests.ps1` geslaagd (5 van 5, 2026-12-13, op PSBAR-CENTRAL): `Test-ADServiceAccount` gaf True, `Register-PSBarTask` registreerde de taak als `gmsa-psbar$` zonder wachtwoord (batch-recht en 4 maprechten toegevoegd), de nachtelijke run eindigde met resultaat 1 (geslaagd met waarschuwingen) en schreef een runbestand met `gmsa-psbar$` als eigenaar, en de synchronisatie bereikte PSBAR-CAFE en PSBAR-AFD1. Hele labtest: 130 s, waarvan 74 s voor de run. |

**Gekozen: beide, met `svc-psbar` als standaard.** Een gMSA lost het
probleem van keuze 7 op: er staat nergens een wachtwoord, ook niet in Task
Scheduler, en een wachtwoordwijziging legt de nachtelijke run niet meer
stil (E5). Maar het vraagt meer van het domein, en een eigen credential
voor de mail kan er niet mee. Daarom bepaalt de configuratie welk account
het is, en werkt alles in PSBar met beide: `Set-PSBarConfig -ServiceAccount`
schakelt om, `Register-PSBarTask` kiest de juiste aanmelding. Bestaande
installaties met `svc-psbar` veranderen niet.

**De KDS-rootsleutel in het lab.** Een nieuwe KDS-rootsleutel wordt pas na
10 uur bruikbaar, zodat hij eerst naar alle domeincontrollers repliceert.
`lab/New-PSBarLabGmsa.ps1` zet het begin van zijn geldigheid 10 uur terug.
Dat mag alleen omdat het lab één domeincontroller heeft; in productie wacht
je die 10 uur.

## 18. Het dashboard (versie 1.4.0)

Keuze 10 koos voor het MVP geen dashboard. De bedreiging uit de SWOT bleef
wel: een tool die niet gebruikt wordt omdat tellen trager is dan kijken. Een
barmedewerker achter de toog werkt niet met een console. Daarom kwam er in
fase 10 toch een venster, onder deze voorwaarde: **het heeft geen eigen
logica**.
- Elke knop roept een publieke cmdlet aan (`New-PSBarStockCount`,
  `Get-PSBarOrderProposal`, `Sync-PSBarData` …).
- Wat het venster nodig heeft om objecten te tonen, zit in **pure functies**
  met eigen tests.

| Alternatief | Getest | Resultaat | Gekozen | Reden |
|---|---|---|---|---|
| WinForms (Microsoft, z.d.-am) | unittests van de pure functies en van de opbouw van elk tabblad zonder het te tonen; handmatig testplan [testplan-dashboard.md](testplan-dashboard.md) | Getest in het lab op 14-12-2026 met het handmatige testplan, met schermafbeeldingen in `docs/images/` (die van versie 1.4.0 staan bij de tag `v1.4.0`). **Starten.** Het venster opent op PSBAR-CAFE (Windows Server Core, Windows PowerShell 5.1) en op PSBAR-CENTRAL. Gestart met `-MTA`, start het zichzelf opnieuw met `-STA`. **Rollen.** De tabbladen volgen de rol: Tellen en Voorraad voor `test.teller` op het verbruikspunt, Voorraad en Bestellen voor `test.manager` centraal, en Voorraad, Bestellen en Status voor `BAR\Administrator`. **Tellen.** Een ongeldige cel wordt rood. Een telling en een levering worden opgeslagen als `test.teller`. **Voorraad.** Producten onder het minimum zijn rood. **Bestellen.** Het voorstel (74 regels) komt in de achtergrond. Exporteren naar Excel en mailen naar de verantwoordelijke werken. **Status.** Healthy is groen en Warning oranje. Synchroniseren met PSBAR-AFD1 uit geeft `Unreachable` voor dat verbruikspunt, en het venster blijft intussen reageren. Een verwijderde snelkoppeling is drift, en Herstellen zet ze terug. **Gevonden en opgelost.** Een barmedewerker mocht de database niet wijzigen (probleemoplossing 17). Het venster bleef onzichtbaar na de herstart met `-STA` (probleemoplossing 18). Kolomkoppen werden afgesneden, en een geselecteerde rij verborg haar kleur. | **ja** | Zit in .NET Framework (Windows PowerShell 5.1) en in PowerShell 7 op Windows: niets te installeren op een verbruikspunt (E3). Het venster wordt in gewone PowerShell opgebouwd, met dezelfde module en dezelfde rollen. Een DataGridView geeft een tabel met invoer, kleuren per rij en een tooltip per cel, wat het tellen nodig heeft. |
| WPF (Microsoft, z.d.-an) | afweging, niet gemeten | – | nee | Kan alles wat WinForms kan en meer (opmaak, schalen), maar de lay-out staat in XAML: een tweede taal naast PowerShell, die je aan de controls moet koppelen. Voor vier tabbladen met tabellen en knoppen biedt het niets wat hier nodig is. Ook WPF vraagt een STA-thread. |
| PowerShell Universal (Ironman Software, z.d.) | afweging, niet gemeten | – | nee | Een webdashboard in PowerShell, bereikbaar vanuit elke browser. Maar het is een aparte server met een eigen installatie, een eigen dienst en een licentie voor de betalende functies (E3). Een verbruikspunt moet ook zonder netwerk werken (E2), en een webserver erbij is een extra aanvalsoppervlak. |
| `Out-GridView` | afweging, niet gemeten | – | nee | Zit in Windows PowerShell en toont objecten met één commando in een tabel, met zoeken en filteren; met `-PassThru` kan de gebruiker regels kiezen. Maar het heeft geen invoervelden, geen eigen knoppen en geen kleuren per rij: een telling invoeren of een fout per cel tonen kan er niet mee. Voor een beheerder die snel iets wil bekijken blijft het nuttig. |

**Wat de keuze vraagt**
- **Een STA-thread.** `Show-PSBarDashboard` start zichzelf opnieuw met
  `-STA` als de thread dat niet is.
- **Geen remote sessie.** Een venster heeft een bureaublad nodig: in een
  remote sessie weigert het dashboard met een duidelijke melding.
- **Een eigen runspace voor trage acties.** Een synchronisatie, de
  statuscontrole en het bestelvoorstel draaien in een aparte runspace
  (`Invoke-PSBarUiBackground`), zodat het venster blijft reageren. Een
  `System.Windows.Forms.Timer` haalt het resultaat terug naar de UI-thread,
  want alleen die mag de controls wijzigen.

**Ook op Windows Server Core.** De verbruikspunten van het lab draaien
Server Core: geen bureaublad, geen startmenu, alleen een opdrachtvenster.
WinForms bestaat daar wel, en het dashboard opent er met
`Show-PSBarDashboard` (schermafbeeldingen `dashboard-tellen.png` en
`dashboard-voorraad.png`). De snelkoppeling **PSBar Tellen** staat in de map
van het startmenu, maar zonder startmenu start je ze daar met
`start "" "C:\ProgramData\Microsoft\Windows\Start Menu\Programs\PSBar Tellen.lnk"`
of rechtstreeks met `Show-PSBarDashboard`. Op een gewone Windows-pc achter de
toog staat ze in het startmenu.

**Testbaarheid.** Vensters tonen kan de CI niet: daar is niemand om te
klikken. Daarom zijn de regels pure functies met eigen unittests:
- `Get-PSBarDashboardTab`: welke tabbladen;
- `ConvertFrom-PSBarCountGrid`: is de invoer geldig;
- `Get-PSBarStockRowStyle` en `Get-PSBarStatusColor`: welke kleur;
- `Select-PSBarOrderLine`: welke regels;
- `ConvertTo-PSBarUiMessage`: welke foutmelding.

De opbouw van elk tabblad wordt getest door de controls te bouwen zonder ze
te tonen. Wat overblijft (hoe het eruitziet, of het blijft reageren) staat in
het handmatige testplan.

## 19. De moderne look van het dashboard (versie 1.4.1)

De labtest van keuze 18 slaagde, maar het venster zag eruit als een
programma van twintig jaar geleden: grijze 3D-knoppen, klassieke tabbladen
en harde kleuren (`LightCoral`, `Orange`). Een barmedewerker beoordeelt een
programma ook op hoe het eruitziet. Deze keuze verandert alleen de opmaak;
de knoppen roepen dezelfde functies aan.

| Alternatief | Getest | Resultaat | Gekozen | Reden |
|---|---|---|---|---|
| Eigen opmaak in WinForms: platte knoppen, verborgen tabbladen met een rij navigatieknoppen, één kleurenschema (Microsoft, z.d.-am) | unittests van het kleurenschema (ook het contrast), van de knoppen, de titelbalk en de navigatie; testplan G | CI groen op 5.1 en 7 (1072 tests geslaagd). In versie 1.5.0 verder uitgewerkt (keuze 20). | **ja** | Niets te installeren, dezelfde code op 5.1 en 7. Alle kleuren staan op één plaats (`Get-PSBarUiTheme`), dus een kleur verandert op één plaats. Een `Button` met `FlatStyle Flat` kan een eigen kleur, een kleur onder de muis en een rand krijgen; een klassiek tabblad niet. |
| De tabbladen zelf tekenen (`DrawMode OwnerDrawFixed`) | afweging, niet gemeten | – | nee | Je tekent elk tabblad zelf in een `DrawItem`-gebeurtenis. Maar de rand rond de pagina en de strook naast de tabbladen tekent Windows nog altijd zelf, in het oude grijs. Meer code voor een half resultaat. |
| Een bibliotheek met thema's, zoals MaterialSkin | afweging, niet gemeten | – | nee | Geeft een volledig Material Design-uiterlijk, maar het is een DLL van derden die op elk verbruikspunt mee moet (E3). Elke update van die DLL zou PSBar ook raken. |
| Overstappen op WPF (Microsoft, z.d.-an) | afweging, niet gemeten | – | nee | WPF kan dit allemaal met stijlen in XAML. Maar het hele dashboard zou opnieuw geschreven moeten worden, in een tweede taal, kort voor de deadline. |

**Wat er veranderde**
- **Kleurenschema.** `Get-PSBarUiTheme` geeft elke kleur als `#RRGGBB`.
  `Get-PSBarUiColor` zet die om naar een kleur voor een control. Een onbekende
  naam geeft een fout, zodat een tikfout geen zwarte of onzichtbare knop
  wordt.
- **Leesbaarheid.** Een test berekent het contrast van elke tekstkleur op
  haar achtergrond, met de formule van WCAG 2.1 (World Wide Web Consortium,
  2018). Elk paar moet minstens 4,5 halen, de norm AA voor gewone tekst.
  Daarom zijn de rijkleuren zachter dan in 1.4.0: zwarte tekst op een licht
  rood blijft beter leesbaar dan op `LightCoral`.
- **Tabbladen.** De `TabControl` blijft, met de pagina's en `Ctrl+Tab`, maar
  haar tabs zijn onzichtbaar (`Appearance FlatButtons`, `ItemSize` 0 op 1).
  Een rij platte knoppen erboven neemt hun plaats in.
- **Knoppen.** De hoofdactie van een tabblad is blauw, de rest wit met een
  grijze rand. Een uitgeschakelde platte knop houdt in WinForms zijn kleur.
  Daarom zet de gebeurtenis `EnabledChanged` hem grijs, zodat een blauwe
  **Opslaan** die niet kan, ook niet klikbaar lijkt.
- **Schaal.** De titelbalk groeit mee met de tekst (`AutoSize`). Zo wordt
  niets afgesneden op een scherm met vergroting.

## 20. Het dashboard in versie 1.5.0

Na versie 1.4.1 werd het dashboard verder vernieuwd. Eerst kwamen er
ontwerpen als afbeelding, en de student koos daaruit vóór er code werd
geschreven:

- **Vier richtingen.** Een zijbalk met kerncijfers, tegels voor een
  aanraakscherm, een donker thema, en een stijl zoals Windows 11. De keuze
  viel op de zijbalk met kerncijfers, met kaarten per host bij Status.
- **Twee uitwerkingen van die keuze.** Gekozen werd versie 2: een lichte
  zijbalk, de cijfers in één balk, filterknoppen en een zijpaneel.
- **Drie kleuren voor versie 2.** Petrol, indigo en donker. Gekozen werd
  indigo.
- **Na het zien van de hostkaarten** vroeg de student de gekleurde rand
  weg te laten: de status en de melding zeggen genoeg.

**Het gekozen ontwerp (mockup).** De afbeeldingen hieronder zijn het
ontwerp dat gekozen werd, getekend in HTML vóór de code bestond, met
voorbeeldgegevens. Het dashboard van versie 1.5.0 volgt dit ontwerp; testplan
H werd in het lab uitgevoerd op het echte venster. Dezelfde afbeeldingen staan
in de [handleiding](handleiding.md).

| Tabblad | Ontwerp |
|---|---|
| Tellen, op een verbruikspunt | ![Ontwerp van Tellen](images/dashboard-tellen.png) |
| Tellen terwijl de gegevens laden (skeleton loading) | ![Ontwerp van het laden](images/dashboard-laden.png) |
| Voorraad op de centrale host, met het paneel Nieuw product | ![Ontwerp van Voorraad met Nieuw product](images/dashboard-voorraad.png) |
| Bestellen | ![Ontwerp van Bestellen](images/dashboard-bestellen.png) |
| Status als hostlijst, zonder gekleurde rand | ![Ontwerp van Status](images/dashboard-status.png) |

Elke knop roept nog altijd dezelfde cmdlet aan; de keuze van 18 (WinForms,
geen eigen logica) blijft. De afwegingen per onderdeel:

**Hoe het laden voelt**

| Alternatief | Getest | Resultaat | Gekozen | Reden |
|---|---|---|---|---|
| Wachtcursor en een leeg venster tot de gegevens er zijn (1.4.x) | lab, versie 1.4.0 | Het venster verscheen pas als de voorraad gelezen was; Bestellen en Status lazen meteen mee, ook als niemand ze opende. | nee | Het lijkt traag, ook als het lezen zelf snel is. |
| Een draaiend icoon of een voortgangsbalk | afweging, niet gemeten | – | nee | Zegt dat er iets gebeurt, maar niet wat er komt, en het venster blijft leeg. |
| Skeleton loading: grijze balkjes in de vorm van de tabel, de kaarten en de cijfers, met een glans die erover schuift | unittests van het tekenen (pixelkleuren), van het wisselen tussen laden en gegevens, en van laden en fout bij Tellen; testplan H | CI groen op 5.1 en 7 (1139 tests geslaagd). Testplan H geslaagd in het lab op 16-12-2026. | **ja** | Het venster staat er meteen en toont waar de gegevens komen. Een volgende Vernieuwen houdt de gegevens zichtbaar en maakt alleen de knoppen grijs, zodat het automatisch vernieuwen van Status niet elke minuut knippert. |

**Hoe het sneller start**

| Alternatief | Getest | Resultaat | Gekozen | Reden |
|---|---|---|---|---|
| Een nieuwe runspace per actie, die telkens de module laadt (1.4.x) | lab, versie 1.4.0 | Werkt, maar elke klik op Vernieuwen of Synchroniseren laadt de module opnieuw. | nee | Elke actie kost een paar seconden extra. |
| Eén pool van achtergrondrunspaces (`RunspaceFactory.CreateRunspacePool`), geopend met `BeginOpen` terwijl het venster opbouwt | unittest: de pool opent zonder te wachten, het achtergrondwerk gebruikt hem eens hij open is, en hij sluit weer | CI groen op 5.1 en 7. | **ja** | De module laadt één keer, op een andere thread, terwijl het venster getekend wordt. Is de pool nog niet open, dan maakt een actie zoals vroeger een eigen runspace: niets wacht ooit op de pool. |
| Een tabblad leest zijn gegevens pas de eerste keer dat het zichtbaar wordt | unittests van `Invoke-PSBarUiTabFirstShow` | CI groen. | **ja** | Wie alleen telt, wacht niet op het bestelvoorstel of op de status van elke host. |
| De 209 bestanden van de module bij de installatie samenvoegen tot één bestand | niet gemeten | – | nee, nu niet | Raakt de hele module en de installatie, niet alleen het dashboard. Zonder meting op een verbruikspunt is niet zeker dat het laden van de module de vertraging is. De meetcommando's staan in testplan H; blijkt het laden van de module de oorzaak, dan wordt dit een volgende stap. |

**Hoe het eruitziet en werkt**

| Onderdeel | Gekozen | Alternatief | Reden |
|---|---|---|---|
| Navigatie | Een witte zijbalk links, met een knop per tabblad, een vierkantje met de eerste letter, en onderaan de gebruiker met zijn initialen | De rij knoppen bovenaan van 1.4.1 | Laat ruimte voor een bovenbalk met de titel en het zoekveld, en past bij beheerprogramma's die de gebruiker kent. |
| Kerncijfers | Pure functies (`Get-PSBarCountSummary` en de andere) die tekst geven; de balk toont alleen | De cijfers berekenen in de code van het venster | Testbaar zonder venster. De cijfers tellen altijd alles wat gelezen werd, ook wat een filter verbergt, zodat ze niet verspringen. |
| Filters | Filterknoppen (`New-PSBarUiSegment`): één klik, en je ziet wat er gefilterd is | Keuzelijsten en vinkjes | Bij Bestellen bleven de keuzelijsten: daar kunnen veel leveranciers zijn. |
| Status | Een kaart per host, de problemen bovenaan, de melding in rood of oranje, zonder gekleurde rand | Een gekleurde tabel (1.4.x); kaarten met een gekleurde rand | Een lange melding is beter leesbaar op een kaart dan in een tabelcel. De rand liet de student weg. |
| Zoeken | Eén zoekveld in de bovenbalk; elk tabblad onthoudt zijn eigen zoektekst (`Test-PSBarUiSearchMatch`, deel van de naam, hoofdletters maken niet uit) | Een zoekveld per tabblad | Eén plaats om te zoeken. Bij Bestellen exporteert en mailt het dashboard alleen wat je ziet, zoals bij de filters. |
| Nieuw product | Een zijpaneel rechts; de tabel blijft zichtbaar; elk veld wordt tijdens het typen gecontroleerd met dezelfde grenzen als `New-PSBarProduct` (`ConvertFrom-PSBarProductForm`) | Een apart venster in het midden | Je ziet de bestaande producten terwijl je typt, en een fout verschijnt meteen bij het veld. Het toevoegen zelf doet `New-PSBarProduct`, met zijn eigen controle van de rol Manager en de centrale host. |

**WinForms-details die het mogelijk maken**
- **Tekenen.** De glans, de bolletjes, het rondje met de initialen en de
  randen tekent PSBar zelf in `Paint`-gebeurtenissen. Daar gebruikt het
  `[Type]::new()` in plaats van `New-Object`, omdat er tientallen keren per
  seconde getekend wordt; `::new()` bestaat sinds PowerShell 5.0, dus ook in
  5.1.
- **Geen leestekens die kunnen ontbreken.** Het bolletje wordt getekend en
  niet getypt: een teken als `●` kan ontbreken in de lettertypen van Windows
  Server Core.
- **Een plaatshouder in het zoekveld.** WinForms van .NET Framework kent
  geen plaatshouder-tekst. Daarom ligt een grijs label over het lege veld.
- **Kleuren.** Elke kleur staat nog altijd in `Get-PSBarUiTheme`, met de
  test van het contrast (WCAG 2.1, minstens 4,5).
