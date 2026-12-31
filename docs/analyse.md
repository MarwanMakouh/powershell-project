# Analyse

## Huidige situatie

Voor je de cafetaria klaarmaakt, controleer je eerst de voorraad. Je schat ongeveer in of er genoeg producten zijn voor de komende shift. Wanneer je denkt dat er niet genoeg voorraad is, haal je extra producten uit de grote voorraad. Dit gebeurt voordat je de tafels schoonmaakt, de wasbak klaarmaakt, het koffieapparaat klaarzet en de versnaperingen klaarlegt.

Iedereen controleert de voorraad op zijn eigen manier. Sommige medewerkers tellen de producten, terwijl anderen gewoon inschatten hoeveel er nog zijn. De controle duurt maximaal 2 minuten.

Wanneer iets bijna op is, verwittig je het hoofd van de keuken en de baas van het woonzorgcentrum. Zij nemen daarna contact op met de leveranciers om de nodige producten te bestellen.

De voorraad werd helemaal niet bijgehouden. Er was geen schrift, Excel-bestand of ander systeem waarin de voorraad werd geregistreerd.

Een concreet voorbeeld was dat de kriek op was. Hierdoor konden de bewoners geen kriek meer bestellen en waren sommige mensen teleurgesteld. Na de shift moest er extra kriek besteld worden om de voorraad opnieuw aan te vullen.

Bij feesten en activiteiten wordt er meer bier besteld en verbruikt. Hoeveel extra er nodig is, hangt af van het aantal aanwezige mensen en hoelang het feest of de activiteit duurt.

## De verbruikspunten

In de cafetaria waren er verschillende soorten producten:

- 5 soorten frisdrank
- 3 soorten gewone bieren, zoals Jupiler en Duvel
- 4 soorten andere bieren, zoals kriek en bruine Leffe, inclusief 0,0%-varianten
- 3 soorten wijn
- 4 soorten chocoladerepen
- 3 soorten chips
- 2 soorten koffie en thee
- 4 soorten ijsjes

Er waren drie verschillende leveranciers: één voor bier en andere alcoholische dranken, één voor frisdranken en één voor snacks.

In de cafetaria was er een computer aanwezig. Daarnaast was er wifi beschikbaar in het volledige gebouw.

PSBar is ontworpen voor meerdere verbruikspunten, omdat er binnen het woonzorgcentrum verschillende plaatsen zijn waar producten worden gebruikt. Het gaat bijvoorbeeld om de keuken, andere cafetaria's in verschillende gebouwen en de kleine keukens op elke verdieping, waar ook drank wordt bijgehouden.

## SWOT van de huidige situatie

| | Positief | Negatief |
|---|---|---|
| **Intern** | **Sterktes.** Iedereen wist waar de producten stonden en hoe alles werkte. De voorraad controleren was eenvoudig en vereiste weinig uitleg of administratie. | **Zwaktes.** Soms waren producten onverwacht op, waardoor bewoners bepaalde producten niet meer konden bestellen. Daarnaast werd de voorraadcontrole soms vergeten of werd niet doorgegeven wanneer een product bijna op was. Hierdoor werden producten soms te laat bijbesteld. |
| **Extern** | **Kansen.** Met een systeem kan de voorraad sneller en beter gecontroleerd worden. Bestellingen kunnen sneller geplaatst worden en het systeem kan op meerdere locaties gebruikt worden. Daarnaast kunnen de juiste medewerkers automatisch verwittigd worden wanneer een product bijna op of volledig op is. | **Bedreigingen.** Een groot risico is dat medewerkers het systeem niet gebruiken. Als medewerkers vergeten om de voorraad aan te passen of producten niet registreren, klopt de voorraad in het systeem niet meer. |

### Wat tijdens het bouwen bleek

Tijdens het bouwen van PSBar kwamen er verschillende technische problemen naar boven. Een belangrijk probleem was dat gewone barmedewerkers de voorraad niet konden opslaan door ontbrekende schrijfrechten op de datamap. Daarnaast werkte bepaalde SQL-code wel op PowerShell 7, maar niet op PowerShell 5.1. Ook waren er problemen met de automatische nachtelijke taak en de verbinding tussen virtuele machines.

Deze problemen toonden aan dat rechtenbeheer, compatibiliteit en een correcte configuratie belangrijker waren dan eerst gedacht. Hiervoor werden aanpassingen gedaan, zoals betere rechten, extra controles en tests op verschillende PowerShell-versies.

## Hoe het ontwerp de zwaktes en bedreigingen aanpakt

PSBar probeert drie belangrijke problemen op te lossen:

1. **Producten die onverwacht opraken:** PSBar houdt de voorraad bij en toont producten onder het minimum in het nachtelijke dagrapport en in het dashboard.
2. **Medewerkers die vergeten de voorraad te controleren:** via het systeem kunnen medewerkers op elk moment het actuele voorraadniveau bekijken.
3. **Medewerkers die het systeem niet gebruiken:** PSBar werkt met persoonlijke accounts en toegangsrechten. Zo kan iedere medewerker met zijn eigen account werken en krijgt iedereen de juiste toegang.

Wanneer de verbinding met de centrale host wegvalt, kan het verbruikspunt lokaal blijven werken. PSBar gebruikt namelijk een lokale SQLite-database. Medewerkers kunnen nog steeds voorraad tellen, leveringen registreren en de voorraad bekijken. Ook de nachtelijke back-up blijft werken. De synchronisatie met de centrale host wordt tijdelijk onderbroken. De centrale host toont dan de laatst gesynchroniseerde gegevens, waardoor de voorraad mogelijk niet meer volledig actueel is. Wanneer de verbinding terug is, worden de gegevens automatisch gesynchroniseerd bij de volgende nachtelijke run. Medewerkers hoeven niets opnieuw in te voeren.

Als niemand de voorraad controleert of de bestelvoorstellen opvolgt, kan PSBar dit niet volledig zelf oplossen:

- Als niemand de e-mail leest of bestelt, plaatst PSBar geen automatische bestelling. Het tekort blijft wel elke nacht in het rapport verschijnen.
- Als niemand de voorraad telt, wordt de voorraad in het systeem onnauwkeurig. PSBar rekent met de laatste telling en de leveringen die daarna geregistreerd zijn. Zonder een nieuwe telling houdt het systeem geen rekening met de producten die ondertussen verkocht of verbruikt zijn.

Daarom blijft het belangrijk dat medewerkers regelmatig de voorraad controleren en de bestelvoorstellen opvolgen.

## Waarom het schaalt

Om een nieuw verbruikspunt toe te voegen, moet de beheerder eerst zorgen dat de nieuwe computer lid is van het domein, DNS correct ingesteld is en WinRM ingeschakeld is. Daarna moet de beheerder de nieuwe computer toevoegen aan PSBar. Dit kan op twee manieren:

- via het configuratiebestand op de centrale host, door één regel toe te voegen met de naam en locatie van het nieuwe verbruikspunt
- via Active Directory, door de computer toe te voegen aan de groep `PSBar-Endpoints` en de locatienaam in te vullen. Hiervoor moet `EndpointSource` in de configuratie op `'ADGroup'` staan

Vervolgens voert de beheerder het commando `Install-PSBar` uit. Dit installeert en configureert PSBar automatisch, maakt de database aan, stelt de rechten in en registreert de onderhoudstaak. Ten slotte kan de beheerder met `Test-PSBarEndpoint` controleren of alles correct werkt.

PSBar kan meerdere verbruikspunten tegelijk installeren en beheren. De beheerder hoeft niet elk verbruikspunt afzonderlijk te installeren, maar kan één opdracht uitvoeren voor alle hosts. Het installatieproces gebeurt grotendeels automatisch en parallel. Dat betekent dat meerdere computers tegelijkertijd worden gecontroleerd en geïnstalleerd. Met `ThrottleLimit` wordt bepaald hoeveel computers tegelijk worden behandeld. In het standaardvoorbeeld zijn dat er vijf.

Niet alles gebeurt tegelijk. Sommige bestanden worden per computer gekopieerd en de gegevens worden centraal opgeslagen. Daardoor duurt het toevoegen van tien verbruikspunten wel langer dan één, maar niet tien keer zo lang. Als één computer niet bereikbaar is of een fout geeft, kunnen de andere computers gewoon verder verwerkt worden.

## Wat er niet opgelost wordt

PSBar neemt bepaalde taken bewust niet volledig over:

- **Zelf bestellingen plaatsen:** PSBar maakt een bestelvoorstel, maar een medewerker moet dit nakijken en zelf de bestelling plaatsen. Zo worden foute bestellingen door bijvoorbeeld een typfout vermeden.
- **Automatisch problemen herstellen:** wanneer er 's nachts afwijkingen worden gevonden, geeft PSBar een melding. Een beheerder beslist zelf wat ermee gebeurt.
- **Gebruikers en wachtwoorden beheren:** dit gebeurt via Active Directory. PSBar gebruikt enkel de bestaande gebruikersgroepen om toegangsrechten te bepalen.
- **Automatisch teruggaan naar een vorige versie:** wanneer een installatie mislukt, wordt niet automatisch teruggekeerd naar de vorige versie. De vorige versie blijft staan en de beheerder kan de installatie opnieuw uitvoeren.

Als ik nog een semester extra tijd had, zou ik eerst waarschuwingen toevoegen voor oude voorraadmetingen. Daarnaast zou ik de back-ups naar een andere host verplaatsen, zodat er minder risico is op gegevensverlies wanneer een computer defect raakt. Daarna zou ik PSBar testen in een echte cafetaria of bar met meerdere verbruikspunten om te zien hoe het systeem in de praktijk werkt. Op langere termijn zou ik een kassasysteem koppelen aan PSBar. Zo kunnen verkopen automatisch van de voorraad worden afgetrokken en is het systeem minder afhankelijk van medewerkers die eraan denken om de voorraad te tellen.

## Wat ik geleerd heb

### PowerShell

In november wist ik nog niet hoeveel er komt kijken bij het bouwen van een groter PowerShell-project. Tijdens het bouwen van PSBar heb ik verschillende belangrijke dingen geleerd:

- **Rekenen scheiden van uitvoeren:** functies die alleen berekeningen uitvoeren, kan je afzonderlijk testen zonder een lab, database of venster nodig te hebben.
- **Alles herhaalbaar maken:** scripts moeten veilig opnieuw uitgevoerd kunnen worden, ook wanneer een vorige uitvoering mislukt is.
- **Tests zijn niet voldoende:** zelfs wanneer alle automatische tests slagen, betekent dat niet dat alles in de praktijk werkt. Zo kon een barmedewerker in het begin geen gegevens opslaan.
- **PowerShell Remoting:** wanneer je opdrachten naar een andere computer stuurt, worden functies en objecten niet zomaar volledig overgedragen. De andere computer kent bijvoorbeeld niet automatisch je eigen functies.
- **Gebruikersrechten:** het account waarmee je werkt, bepaalt wat je wel en niet kan uitvoeren. Als administrator werkte alles, maar een gewone barmedewerker kon niet opslaan.
- **Foutmeldingen onderzoeken:** de foutmelding toont niet altijd de echte oorzaak. Soms moet je in het Windows Event Log kijken om het probleem te vinden.

### Active Directory, DNS, Kerberos en remoting

Tijdens het werken in mijn lab heb ik verschillende problemen ontdekt en geleerd hoe deze onderdelen met elkaar samenwerken.

- **DNS:** na het toevoegen van een VM aan het domein had deze geen A-record. WinRM werkte, maar aanmelden gaf een Kerberos-fout. Het probleem zat bij DNS. Dit werd opgelost met `Register-DnsClient`.
- **Kerberos:** Kerberos werkt met namen en niet alleen met een wachtwoord. Als de hostnaam niet gevonden wordt, kan de verbinding geweigerd worden, zelfs wanneer het wachtwoord juist is.
- **Active Directory:** het is belangrijk om accounts volledig te benoemen. Na een domain join kan `Administrator` dubbelzinnig zijn. `BAR\Administrator` en `PSBAR-CENTRAL\Administrator` zijn bijvoorbeeld twee verschillende accounts. Ook moet een gebruiker opnieuw aanmelden voordat nieuwe groepslidmaatschappen actief worden.
- **PowerShell Remoting:** code wordt uitgevoerd op de andere computer met de rechten van het account waarmee je daar werkt. Eigen functies en variabelen zijn niet automatisch beschikbaar. Variabelen kan je doorgeven met `$using:`.

### Het probleem dat de meeste tijd kostte

Het opbouwen van het lab en vooral de verbinding met de virtuele machines heeft het meeste tijd gekost. Het script gaf aan dat het wachtwoord fout was, terwijl het handmatig wel werkte. Uiteindelijk bleken er meerdere oorzaken te zijn:

- PowerShell Direct verbrak de verbinding omdat de VM nog aan het opstarten was.
- `Administrator` was dubbelzinnig geworden na het toevoegen aan het domein.
- Soms ontbrak het DNS-record van de virtuele machine.

Tussen 30 november en 1 december waren er vier aanpassingen nodig om deze problemen op te lossen. Hieruit heb ik geleerd om foutmeldingen niet zomaar te vertrouwen en problemen stap voor stap te onderzoeken. Eerst controleer ik de naam, daarna de verbinding en vervolgens het account.

### Wat de experimenten mij leerden

De belangrijkste les die ik uit de experimenten heb geleerd, is dat de gevaarlijkste fouten soms geen foutmelding geven. Er kunnen dus gegevens verloren gaan zonder dat je het merkt.

- **JSON tegenover SQLite:** bij twee schrijvers tegelijk gingen op PowerShell 5.1 maar liefst 155 van de 1000 records verloren bij JSON. Daarvan verdwenen er 125 zonder foutmelding. SQLite verloor geen enkel record.
- **Back-ups maken:** op PowerShell 7 waren 4 van de 20 databasekopieën beschadigd. Op PowerShell 5.1 waren alle 20 kopieën goed. Dat het op 5.1 goed ging, was toeval: een kopie raakt beschadigd wanneer ze gemaakt wordt terwijl er net gegevens worden weggeschreven. Hierdoor leerde ik dat een gewone kopie geen betrouwbare back-up is.
- **Databaseprestaties:** ik ontdekte dat de database zelf niet traag was, maar dat het aanroepen van de PSSQLite-cmdlet per rij veel tijd kostte. Rechtstreeks werken met SQLite was veel sneller.
- **Excel afsluiten:** zelfs wanneer je `Quit()` gebruikt, kan Excel op de achtergrond blijven draaien. Je moet de processen dus extra opruimen.

Ook heb ik geleerd dat groene tests niet automatisch betekenen dat alles in de praktijk werkt. De automatische tests waren geslaagd, maar een gewone barmedewerker kon toch geen gegevens opslaan omdat de labtests alleen met een administrator werden uitgevoerd. Ten slotte ontdekte ik dat meer tests niet altijd betere tests betekenen. Het aantal tests kon verminderd worden van 1139 naar 807, terwijl de testdekking hetzelfde bleef.

### Wat ik anders zou aanpakken

De technologie die ik voor PSBar heb gekozen, zou ik behouden. Wel zou ik het project in een andere volgorde aanpakken. Ik zou eerst alles testen met echte gebruikers voordat ik het systeem verder uitbreid.

- **Vanaf dag één testen als barmedewerker:** ik zou niet alleen testen als administrator. De fout waardoor een gewone Teller geen gegevens kon opslaan, zat al sinds het MVP in het systeem en werd pas bij versie 1.4.0 ontdekt.
- **Eerst een overzicht van de rechten maken:** ik zou vooraf bepalen welk account welke rechten nodig heeft op welke computer. Zo kunnen problemen zoals bij de nachtelijke taak vermeden worden.
- **PowerShell-versies vooraf controleren:** ik zou vanaf het begin rekening houden met zowel PowerShell 5.1 als 7. Zo kunnen compatibiliteitsproblemen vroeger ontdekt worden.
- **Experimenten uitvoeren voordat ik begin te bouwen:** de experimenten gebeurden pas op 6 december, toen veel technische keuzes al gemaakt waren. Door dit vroeger te doen, had ik bepaalde problemen sneller kunnen ontdekken.
- **Eerder met een gebruiker overleggen:** het dashboard heeft drie verschillende versies van het uiterlijk gekregen. Door vooraf een schets met een gebruiker te bespreken, had ik tijd kunnen besparen.
- **Problemen meteen documenteren:** ik zou foutmeldingen en oplossingen direct noteren. Van sommige problemen in het lab heb ik de exacte foutmelding niet meer.

Wat ik zeker zou behouden:

- een lokale SQLite-database per verbruikspunt, zodat het systeem zonder netwerkverbinding blijft werken
- een centrale host die de gegevens van alle verbruikspunten verzamelt
- gebruikersrollen via Active Directory-groepen
- scripts en opdrachten die veilig opnieuw uitgevoerd kunnen worden
