# Probleemoplossing

De problemen die tijdens het bouwen van het lab en van PSBar echt
voorkwamen: wat je ziet, de oorzaak, hoe het opgespoord werd, de oplossing,
en of de scripts het intussen voorkomen.

> **Nog aan te vullen door de student:** bij de problemen 4 en 5 zijn de
> symptomen en de opsporing algemeen beschreven, niet uit de logboeken van
> dit project. Vul daar de exacte foutmelding en wat je toen zag aan.

## Overzicht

| # | Probleem | Voorkomen in de scripts |
|---|---|---|
| 1 | PowerShell Direct geeft `PSSessionStateBroken` bij de eerste verbinding | ja |
| 2 | De promotie van DC01 faalt met fout 8200 | ja, met controles vooraf |
| 3 | Na de domain join heeft een VM geen A-record in DNS | ja |
| 4 | Kerberos weigert de verbinding door een oud ticket | nee |
| 5 | Aanmelden faalt door een andere toetsenbordindeling in de VM | niet nodig: de scripts typen geen wachtwoorden |
| 6 | Credentials zonder voorvoegsel zijn dubbelzinnig na een domain join | ja |
| 7 | De taak DailyRun start niet (0x80070569) | ja |
| 8 | Bestanden kopiëren naar de VM faalt: `SQLite.Interop.dll` in gebruik | ja |
| 9 | Nieuwere SQLite-syntaxis (upsert, `VACUUM INTO`) werkt niet in Windows PowerShell 5.1 | ja |

## 1. PowerShell Direct geeft `PSSessionStateBroken` bij de eerste verbinding

**Symptomen.** De eerste `Invoke-Command -VMName` of `New-PSSession -VMName`
na het starten van een VM, of na een tijd zonder verbinding, faalt met
`PSSessionStateBroken` of "A remote session might have ended". Dezelfde
opdracht een halve minuut later lukt.

**Oorzaak.** PowerShell Direct loopt via de dienst `vmicvmsession` (Hyper-V
PowerShell Direct Service) in de VM. Die start standaard pas als er een
verbinding binnenkomt. Is ze nog aan het starten, of maakt Windows bij een
eerste aanmelding nog het gebruikersprofiel aan, dan breekt de sessie af.

**Opsporing.** Het patroon "eerste poging faalt, tweede lukt" wees op iets
dat nog opstartte. In de VM stond `vmicvmsession` op opstarttype Manual
(gestart bij een trigger).

**Oplossing.**

- `lab/Set-PSBarLabHost.ps1` zet `vmicvmsession` op **Automatic**, zodat de
  dienst al draait als de host verbindt.
- `Connect-LabVM` in `lab/PSBarLab.Common.ps1` probeert elke verbinding,
  ook de allereerste, tot drie keer met 15 seconden ertussen. Een afgebroken
  sessie wordt altijd opnieuw geprobeerd. Lukt het niet, dan toont de melding
  ook de toestand en de heartbeat van de VM.

**Voorkomen:** ja. Alle labscripts verbinden via `Connect-LabVM`.

## 2. De promotie van DC01 faalt met fout 8200

**Symptomen.** `Install-ADDSForest` in `lab/Install-PSBarLabDomain.ps1` stopt
met fout 8200. De melding zelf zegt weinig.

**Oorzaak.** In `C:\Windows\debug\dcpromo.log` en in het eventlog Directory
Service staat **event 1168** met interne foutwaarde **1327**
(`ERROR_ACCOUNT_RESTRICTION`: "Account restrictions are preventing this user
from signing in"). Bij een nieuw forest wordt het lokale Administrator-account
de domeinbeheerder. Een beperking op dat account hield de promotie tegen,
zoals een account zonder de eigenschap "wachtwoord vereist".

**Opsporing.** De algemene fout 8200 leidde naar `dcpromo.log` en event 1168.
De interne code 1327 is omgezet naar tekst met
`[ComponentModel.Win32Exception]1327`. Dat wees naar het
Administrator-account, het enige account dat bij de promotie verandert.

**Oplossing.** `Install-PSBarLabDomain.ps1` controleert nu alles **voor** het
iets installeert:

1. Het lokale Administrator-account met `Get-LocalUser`: `Enabled`,
   `PasswordRequired` en `UserMayChangePassword` moeten waar zijn. Een
   ontbrekende "wachtwoord vereist" herstelt het script met
   `net user Administrator /passwordreq:yes`. Bij elke andere afwijking stopt
   het met de oplossing.
2. Het DSRM-wachtwoord voldoet aan de standaardregels van het domein:
   minstens 7 tekens en drie van de vier soorten tekens.
3. `Test-ADDSForestInstallation` draait met dezelfde parameters als de
   promotie. Alles behalve `Success` stopt het script, met de reden.
4. Faalt `Install-ADDSForest` toch, dan leest het script zelf de foutregels
   uit `dcpromo.log` en event 1168, en vertaalt het de interne codes naar
   leesbare tekst.

**Voorkomen:** ja. Daarna lukte de promotie.

## 3. Na de domain join heeft een VM geen A-record in DNS

**Symptomen.** Na `Add-Computer` en de herstart faalt `Invoke-Command`
naar de VM vanaf een andere machine met een Kerberos-fout.
`Test-WSMan` zonder aanmelding werkt wel: WinRM draait dus.

**Oorzaak.** Een lid van het domein registreert zichzelf normaal in DNS na
de join, maar dat gebeurt niet altijd op tijd. Zonder A-record vindt
Kerberos geen service principal voor de hostnaam, en weigert het de
verbinding.

**Opsporing.** Omdat `Test-WSMan` werkte en de aanmelding niet, lag het aan
de naam en niet aan WinRM. Op DC01 gaf
`Get-DnsServerResourceRecord -ZoneName bar.lab -RRType A` geen record voor
die VM.

**Oplossing.** `Register-DnsClient` in de VM (of `ipconfig /registerdns`)
registreert het record meteen.

**Voorkomen:** ja. `lab/Invoke-PSBarLabSetup.ps1` controleert na de join op
DC01 voor elke VM het A-record. Alleen als het ontbreekt of een verkeerd
IP-adres heeft, voert het `Register-DnsClient` uit in de VM, en controleert
het opnieuw. Fase 8 en `lab/Test-PSBarLab.ps1` controleren het record nog
eens.

## 4. Kerberos weigert de verbinding door een oud ticket

**Symptomen.** *(algemeen beschreven; vul de exacte melding aan)* Na het
opnieuw opbouwen, hernoemen of opnieuw lid maken van een VM faalt
`Invoke-Command` of `Enter-PSSession` met een Kerberos-fout, terwijl DNS,
WinRM en het wachtwoord in orde zijn. Vanaf een andere machine lukt dezelfde
verbinding wel.

**Oorzaak.** Windows bewaart Kerberos-tickets in een cache per
aanmeldsessie, standaard tot 10 uur. De client had nog een serviceticket
voor `HTTP/<host>` van het oude computeraccount. Dat ticket is versleuteld
met de sleutel van het oude account; de nieuwe VM kan het niet ontcijferen
en weigert het.

**Opsporing.** *(algemeen beschreven)* `klist` toont de tickets van de
huidige sessie. Daar stond een ticket voor de VM van voor de herbouw.

**Oplossing.** De tickets van de huidige sessie wissen en opnieuw verbinden.
Kerberos vraagt dan een nieuw ticket aan:

```powershell
klist purge
```

Afmelden en opnieuw aanmelden heeft hetzelfde effect.

**Voorkomen:** nee. Het gebeurt alleen na het herbouwen van een VM, buiten
PSBar. Zet een VM terug naar een checkpoint, zet dan alle VM's terug naar
hetzelfde checkpoint (`lab/Reset-PSBarLab.ps1`), zodat de computeraccounts
op DC01 en in de VM's bij elkaar passen.

## 5. Aanmelden faalt door een andere toetsenbordindeling in de VM

**Symptomen.** *(algemeen beschreven; vul aan)* Aanmelden in het
consolevenster van de VM (Hyper-V Manager, Connect) faalt met "the user name
or password is incorrect", terwijl hetzelfde wachtwoord via PowerShell
Direct vanaf de host wel werkt.

**Oorzaak.** De VM gebruikt een andere toetsenbordindeling dan het fysieke
toetsenbord, bijvoorbeeld de Amerikaanse indeling in de VM en een Belgisch
AZERTY-toetsenbord. Het consolevenster stuurt de toetsen door, en de VM
vertaalt ze met haar eigen indeling: `a` wordt `q`, `z` wordt `w`, cijfers
en leestekens veranderen. Het getypte wachtwoord is dus een ander
wachtwoord. Via PowerShell Direct gaat het wachtwoord als tekst mee in een
`PSCredential`, en speelt de indeling geen rol.

**Opsporing.** *(algemeen beschreven)* Het wachtwoord in het veld van de
gebruikersnaam typen toont welke tekens er echt aankomen.

**Oplossing.** Op het aanmeldscherm de juiste indeling kiezen (rechtsonder,
of Windows-toets + spatie), of de indeling in de VM aanpassen:

```powershell
Set-WinUserLanguageList -LanguageList nl-BE -Force
```

**Voorkomen:** niet nodig. De labscripts werken via PowerShell Direct met een
`PSCredential` vanaf de host en typen nooit een wachtwoord in een VM.

## 6. Credentials zonder voorvoegsel zijn dubbelzinnig na een domain join

**Symptomen.** `Invoke-PSBarLabSetup.ps1` meldde "The credential is invalid"
bij PSBAR-CENTRAL, terwijl een handmatige test met dezelfde wachtwoorden
lukte: `PSBAR-CENTRAL\Administrator` en `BAR\Administrator` werkten allebei,
zolang je opnieuw probeerde bij `PSSessionStateBroken`.

**Oorzaak.** Twee fouten samen:

- Het script gebruikte voor het lokale account de naam `Administrator`, zonder
  voorvoegsel. Op een lid van het domein is die naam dubbelzinnig: Windows
  kan ze als het domeinaccount lezen, en dan klopt het lokale wachtwoord niet.
- Een afgebroken sessie (probleem 1) werd als een credentialfout gemeld.

**Opsporing.** De handmatige test met expliciete namen lukte. Daarmee lag het
probleem in het script, niet in de wachtwoorden.

**Oplossing.**

- Elk account heeft een expliciet voorvoegsel. `Get-LabLocalCredential` geeft
  `<VMName>\Administrator` met het lokale wachtwoord. Een verse VM heet nog
  `WIN-...`, daarom volgt daarna `.\Administrator` ("deze computer").
  Het domeinaccount is `BAR\Administrator`.
- "The credential is invalid" geldt pas als een verkeerd wachtwoord wanneer
  die fout twee keer na elkaar komt. Eén credentialfout, of een vlak na een
  afgebroken sessie, wordt opnieuw geprobeerd.
- Bij de start test het script het lokale en het domeinaccount apart, en
  zegt het meteen welk wachtwoord niet klopt.

**Voorkomen:** ja. Nergens in de labscripts staat nog een accountnaam zonder
voorvoegsel.

## 7. De taak DailyRun start niet (0x80070569)

**Symptomen.** De Lab-test van de geplande taken wachtte vijf minuten op de
nachtelijke run en faalde. In Task Scheduler bleven "Last Run Time" op 1999 en
"Last Run Result" op `0x41303` ("has not yet run").

**Oorzaak.** Een taak met een opgeslagen wachtwoord meldt het account aan als
batchtaak. Daarvoor is het gebruikersrecht **"Log on as a batch job"**
(`SeBatchLogonRight`) nodig. Dat recht hadden alleen Administrators, Backup
Operators en Performance Log Users, niet `svc-psbar`.

**Opsporing.** Een mislukte aanmelding verandert de laatste runtijd en het
resultaat in Task Scheduler niet. De geschiedenis in het eventlog
`Microsoft-Windows-TaskScheduler/Operational` toonde **event 101** ("failed to
start") met resultaatcode 2147943785 = `0x80070569`
(`ERROR_LOGON_TYPE_NOT_GRANTED`). `secedit /export` toonde wie het recht had.

**Oplossing.** `Register-PSBarTask -Type DailyRun` geeft het serviceaccount het
recht met `Grant-PSBarBatchLogonRight` (via `secedit`, alleen dat ene recht).
`Get-PSBarHostStatus` leest nu ook event 101, zodat een mislukte start als
`LastTaskResult` verschijnt en `Test-PSBarEndpoint` ze meldt.

**Voorkomen:** ja.

## 8. Kopiëren naar de VM faalt: `SQLite.Interop.dll` in gebruik

**Symptomen.** `lab/Sync-PSBarLabRepo.ps1` stopte met "Access to the path
'SQLite.Interop.dll' is denied".

**Oorzaak.** Een PowerShell-sessie op de VM had PSBar geladen uit
`C:\PSBar`, en daarmee de native DLL van SQLite. Windows laat een geladen DLL
niet overschrijven. Het script kopieerde elke keer alle bestanden, ook de
ongewijzigde.

**Opsporing.** De bestandsnaam in de foutmelding, en het feit dat het lukte
na het sluiten van de sessies op de VM.

**Oplossing.** Het script vergelijkt nu de SHA256-hash van elk bestand en
kopieert alleen wat gewijzigd is. De DLL verandert bijna nooit en wordt dus
niet meer aangeraakt. Moet een bestand in gebruik toch vervangen worden, dan
noemt het script het bestand en zegt het welke sessies te sluiten.

**Voorkomen:** ja, behalve als de DLL zelf verandert.

## 9. Nieuwere SQLite-syntaxis werkt niet in Windows PowerShell 5.1

**Symptomen.** Het importeren van de catalogus werkte op PowerShell 7 en
faalde op Windows PowerShell 5.1 met `near "ON": syntax error`, bij een
`INSERT ... ON CONFLICT(Id) DO UPDATE` (upsert).

**Oorzaak.** PSSQLite laadt onder 5.1 System.Data.SQLite 1.0.96, met SQLite
3.8.8.3 uit 2015. Onder PowerShell 7 laadt het een nieuwere build, met SQLite
3.30.1. Upsert bestaat pas sinds SQLite 3.24, `VACUUM INTO` sinds 3.27.

**Opsporing.** De fout kwam alleen op 5.1, dus het lag aan de SQLite-versie
en niet aan de query. De versie in de meegeleverde
`PSBar/vendor/PSSQLite/1.1.0/x64/SQLite.Interop.dll` en `x86/...` was 3.8.8.3,
die in `core/win-x64/...` 3.30.1.

**Oplossing.**

- `Invoke-PSBarUpsert` doet een `SELECT` en daarna een `INSERT` of `UPDATE`,
  binnen de transactie. Dat werkt op elke SQLite-versie.
- `Backup-PSBarDatabase` gebruikte eerst `VACUUM INTO` vanaf SQLite 3.27 en
  anders de Online Backup API. Dat faalde nooit, maar elke shell testte maar
  één van de twee paden, en de geplande taak draait altijd in 5.1, dus het pad
  met `VACUUM INTO` werd in productie nooit gebruikt. Nu gebruikt het altijd
  de Online Backup API (`SQLiteConnection.BackupDatabase`): één pad, getest op
  5.1 en op 7.

**Voorkomen:** ja.

- De CI draait elke test op 5.1 en op 7.
- `Tests/Integration/SqliteCompatibility.Tests.ps1` toont de SQLite-versie in
  de naam van de test, voert elke SQL-functie die de module gebruikt uit op
  die versie, en doorzoekt de SQL van de module op syntaxis die nieuwer is dan
  SQLite 3.8.8.3 (upsert, `VACUUM INTO`, `RETURNING`, window functions, ...).

## Algemene tips

- **Eerst `-WhatIf`.** Elke PSBar-cmdlet die iets wijzigt, toont dan wat er
  zou gebeuren.
- **`-Verbose`** toont elke stap. Het logbestand
  `C:\ProgramData\PSBar\logs\psbar-JJJJ-MM-DD.log` bevat ze ook, met
  gebruiker en computer.
- **`Test-PSBarEndpoint -IncludeCentral`** is de eerste controle bij elk
  probleem met een verbruikspunt.
- **Een nieuw groepslidmaatschap** telt pas na opnieuw aanmelden: het staat in
  het Windows-token.
