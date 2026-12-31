# Testplan dashboard (versie 1.4.0, look 1.4.1, vernieuwd in 1.5.0)

Handmatige tests van `Show-PSBarDashboard` in het lab. De unittests
(`Tests/Unit/Dashboard*.Tests.ps1`) testen de pure functies en de opbouw van
de vensters zonder ze te tonen. Of een venster er goed uitziet, reageert en
de juiste meldingen geeft, test je hier met de hand.

**Resultaat.** De delen A tot en met H zijn door de student in het lab
doorlopen en geslaagd op 16-12-2026 (versie 1.5.0). De kolom **Resultaat** is
leeg gelaten, zodat je het plan opnieuw kan invullen bij een volgende ronde.

**Voorbereiding**

1. Kopieer de code naar het lab en installeer ze. Doe dit vanaf de Hyper-V-host
   en daarna op PSBAR-CENTRAL:
   - `.\lab\Sync-PSBarLabRepo.ps1 -Credential $admin`;
   - `Import-Module C:\PSBar\PSBar\PSBar.psd1 -Force`;
   - `Initialize-PSBarCentral ... -InstallModule`, of
     `& (Get-Module PSBar) { Copy-PSBarModule }`;
   - `Install-PSBar -Force`.
2. Open de console van de VM in Hyper-V Manager (Verbinden). Een remote sessie
   heeft geen bureaublad.
3. Accounts:
   - `BAR\Administrator`: lid van PSBar-Admins;
   - `BAR\test.manager`: lid van PSBar-Managers;
   - `BAR\test.teller`: lid van PSBar-Tellers.
4. Vul de kolom **Resultaat** in met *OK* of *NOK*, de datum en wat je zag.

## A. Starten en tabbladen per rol

| # | Test | Stappen | Verwacht resultaat | Resultaat |
|---|---|---|---|---|
| A1 | Snelkoppeling op een verbruikspunt | Meld je op PSBAR-CAFE aan als `BAR\test.teller`. Open het startmenu. | **PSBar Tellen** staat in het startmenu. Erop klikken opent het dashboard zonder zwart consolevenster. | |
| A2 | Tabbladen voor een Teller op een verbruikspunt | Start **PSBar Tellen** als `BAR\test.teller` op PSBAR-CAFE. | Tabbladen **Tellen** en **Voorraad**. Statusbalk: `Host: PSBAR-CAFE (Endpoint)`, `Gebruiker: BAR\test.teller`, `Rol: Teller`, `Laatste actie: … producten geladen`. | |
| A3 | Tabbladen voor een Manager centraal | Start **PSBar Beheer** als `BAR\test.manager` op PSBAR-CENTRAL. | Tabbladen **Voorraad** en **Bestellen**, geen Status. `Rol: Manager`. | |
| A4 | Tabbladen voor een Admin centraal | Start **PSBar Beheer** als `BAR\Administrator` op PSBAR-CENTRAL. | Tabbladen **Voorraad**, **Bestellen** en **Status**. `Rol: Admin`. | |
| A5 | Geen enkel tabblad | Start **PSBar Beheer** als `BAR\test.teller` op PSBAR-CENTRAL. | Een melding "Je hebt geen rol …" en geen venster. In het logbestand een waarschuwing. | |
| A6 | Opnieuw starten met -STA | Typ in PowerShell op de console `powershell.exe -MTA -NoProfile -Command "Show-PSBarDashboard"`. | Het dashboard opent toch: het startte zichzelf opnieuw met `-STA`. | |
| A7 | Geen remote sessie | Op de Hyper-V-host: `Enter-PSSession -VMName PSBAR-CENTRAL -Credential $admin`, dan `Show-PSBarDashboard`. | Een fout dat er geen bureaublad is, zonder venster. | |

## B. Tellen

| # | Test | Stappen | Verwacht resultaat | Resultaat |
|---|---|---|---|---|
| B1 | Ongeldige invoer | Typ in **Nieuwe telling** achtereenvolgens `abc`, `-3` en `2,5`. Wijs de cel aan met de muis. | De cel wordt meteen rood tijdens het typen, de tooltip geeft de reden ("Dit is geen getal…", "…niet negatief…", "…geen komma of punt."). **Opslaan** is uitgeschakeld. | |
| B2 | Ongeldige invoer verbeteren | Vervang de rode cel door `12`. | De cel wordt weer normaal, **Opslaan** wordt weer actief. | |
| B3 | Spaties en lege cellen | Typ ` 7 ` (met spaties) bij een product, laat de rest leeg. | De cel is geldig. | |
| B4 | Opslaan | Vul 3 producten in, klik **Opslaan**. | Melding "De telling is opgeslagen: 3 product(en) geteld." Vorige telling toont de nieuwe aantallen, Nieuwe telling is leeg. `Get-PSBarStockCount -Last 1 -IncludeLines` toont één telling met 3 regels. | |
| B5 | Niets ingevuld | Klik **Opslaan** zonder iets in te vullen. | Melding "Er is niets ingevuld…", niets opgeslagen. | |
| B6 | Levering | Klik **Levering registreren**, kies een product, aantal 24, **Registreren**. | Bevestiging "De levering is geregistreerd: 24 x …". Op Voorraad (na **Vernieuwen**) is de voorraad met 24 gestegen. | |
| B7 | Levering annuleren | Open het leveringsvenster en klik **Annuleren**. | Er gebeurt niets. | |
| B8 | Groot lettertype | Bekijk de tabel van op een meter afstand. | Producten en aantallen zijn goed leesbaar; de rijen zijn ruim genoeg om met de muis of een vinger aan te klikken. | |

## C. Voorraad

| # | Test | Stappen | Verwacht resultaat | Resultaat |
|---|---|---|---|---|
| C1 | Kleuren | Open **Voorraad** op PSBAR-CAFE. Zorg voor één product onder het minimum en één dat nooit geteld werd. | Onder minimum: rood. Nooit geteld: grijs, met `?` als voorraad. | |
| C2 | Enkel onder minimum | Vink **Enkel onder minimum** aan. | Alleen de rode regels blijven staan. Uitvinken toont alles weer. | |
| C3 | Locatie centraal | Op PSBAR-CENTRAL: kies in **Locatie** `Cafetaria`, dan `Alle`. | Eerst alleen de cafetaria, dan alle locaties, met de kolom Locatie. | |
| C4 | Vernieuwen | Registreer een levering in de console, klik **Vernieuwen**. | De nieuwe voorraad staat in de tabel; de statusbalk toont "Voorraad vernieuwd". | |

## D. Bestellen

| # | Test | Stappen | Verwacht resultaat | Resultaat |
|---|---|---|---|---|
| D1 | Ophalen in de achtergrond | Open **Bestellen** en sleep tijdens het laden het venster rond. | Het venster blijft reageren; **Vernieuwen** is uitgeschakeld en de cursor is een wachtcursor tot het voorstel er is. | |
| D2 | Filters | Kies een leverancier, dan een locatie, dan twee keer `Alle`. | De tabel toont telkens alleen de gekozen regels. | |
| D3 | Activiteiten | Plan een activiteit (`New-PSBarActivity`) in de bestelperiode en klik **Vernieuwen**. | De kolom **Activiteiten** verschijnt met de naam van de activiteit. | |
| D4 | Exporteren | Klik **Exporteren naar Excel**, kies een map. | In die map staat `bestelvoorstel_<datum>.xlsx`, en de map opent in Verkenner. Met een filter staan alleen de zichtbare regels in het bestand. | |
| D5 | Exporteren annuleren | Klik **Exporteren naar Excel** en annuleer de mapkeuze. | Er wordt niets geschreven. | |
| D6 | Mailen | Klik **Mailen naar verantwoordelijke**. | Een vraag toont het adres uit `Mail.To` en het aantal regels. Na **Ja**: een bevestiging, en een nieuw `.eml` in de PickupDirectory. | |
| D7 | Mailen weigeren | Klik **Mailen naar verantwoordelijke**, dan **Nee**. | Er wordt niets verstuurd. | |

## E. Status

| # | Test | Stappen | Verwacht resultaat | Resultaat |
|---|---|---|---|---|
| E1 | Tabel en kleuren | Open **Status** als `BAR\Administrator`. | Een rij per verbruikspunt en de centrale host, groen voor Healthy, oranje voor Warning. Laatste sync in lokale tijd, meldingen in één kolom. | |
| E2 | Synchroniseren terwijl een verbruikspunt uit staat | Zet PSBAR-AFD1 uit (`Stop-VM PSBAR-AFD1`). Klik **Synchroniseren nu**. | De statusbalk toont "Bezig met synchroniseren...". Daarna een samenvatting: PSBAR-CAFE `Synced`, PSBAR-AFD1 `Unreachable` met de reden. De tabel toont PSBAR-AFD1 in het rood. | |
| E3 | Het venster blijft reageren tijdens een synchronisatie | Klik **Synchroniseren nu** en wissel meteen van tabblad, sleep het venster, verander de grootte. | Alles reageert; Windows toont nooit "(Not responding)". **Synchroniseren nu** is uitgeschakeld tot het klaar is. | |
| E4 | Drift controleren | Verwijder op PSBAR-CAFE de snelkoppeling **PSBar Tellen** uit het startmenu. Klik **Drift controleren**. | Een venster toont de afwijking `StartMenuShortcut` op PSBAR-CAFE. | |
| E5 | Herstellen | Klik in dat venster **Herstellen**, dan **Ja**. | Een samenvatting met `Repaired`; de snelkoppeling staat terug in het startmenu van PSBAR-CAFE. | |
| E6 | Automatisch vernieuwen | Laat het tabblad 2 minuten open; kijk naar de tijd van de laatste actie. Haal daarna het vinkje **Elke 60 seconden vernieuwen** weg. | Met vinkje: elke minuut "Status vernieuwd". Zonder vinkje: niet meer. | |

## F. Fouten

| # | Test | Stappen | Verwacht resultaat | Resultaat |
|---|---|---|---|---|
| F1 | Begrijpelijke fout | Hernoem tijdelijk het configuratiebestand op PSBAR-CAFE en start **PSBar Tellen**. | Een melding "Het dashboard openen is niet gelukt:" met de reden, zonder stack trace. In het logbestand staat de fout. Zet het bestand daarna terug. | |
| F2 | Fout bij opslaan | Deactiveer centraal een product, rol uit (`Install-PSBar -Force`), en tel het in het oude venster. | Een melding met de reden; de ingevulde waarden blijven staan. | |

## G. De moderne look (versie 1.4.1)

| # | Test | Stappen | Verwacht resultaat | Resultaat |
|---|---|---|---|---|
| G1 | Titelbalk | Start **PSBar Tellen** als `BAR\test.teller` op PSBAR-CAFE. | Bovenaan een donkere balk: links **PSBar** met "Tellen en voorraad", rechts `PSBAR-CAFE (Endpoint)`, `BAR\test.teller` en `Rol: Teller`. Centraal staat er "Beheer". | |
| G2 | Navigatie | Klik op **Voorraad**, dan op **Tellen**. Druk daarna in de tabel op `Ctrl+Tab`. | Er zijn geen klassieke tabbladen meer. De knop van het zichtbare tabblad is blauw, de andere grijs. Na `Ctrl+Tab` verspringt ook de blauwe knop. | |
| G3 | Knoppen | Bekijk de knoppen op elk tabblad en ga er met de muis over. | De hoofdactie is blauw (**Opslaan**, **Mailen naar verantwoordelijke**, **Synchroniseren nu**), de rest wit met een grijze rand. Onder de muis worden ze donkerder; de cursor is een hand. | |
| G4 | Uitgeschakelde knop | Typ `abc` in **Nieuwe telling**. Corrigeer daarna naar `5`. | **Opslaan** wordt grijs zolang de cel fout is, en daarna weer blauw. | |
| G5 | Kleuren van de rijen | Open **Voorraad** en (als Admin) **Status**. | Onder minimum en Unreachable zijn lichtrood, Warning lichtoranje, Healthy lichtgroen, nooit geteld lichtgrijs. De tekst is overal goed leesbaar, ook op een geselecteerde rij. | |
| G6 | Vergroting | Zet de schaal van het scherm op 150 % (Instellingen, Beeldscherm) en start het dashboard opnieuw. | Niets is afgesneden: de titelbalk, de knoppen en de kolomkoppen worden groter. | |

## H. Versie 1.5.0: zijbalk, laden, filters, zoeken en Nieuw product

Deel G beschrijft de look van 1.4.1. Sinds 1.5.0 zitten de tabbladen in een
zijbalk links: test G1 en G2 gelden niet meer, deel H vervangt ze.

| # | Test | Stappen | Verwacht resultaat | Resultaat |
|---|---|---|---|---|
| H1 | Zijbalk en bovenbalk | Start het dashboard als `BAR\test.teller` op PSBAR-CAFE. | Links een witte zijbalk: een indigo vierkant met **P**, "PSBar" en "Tellen en voorraad"; **Tellen** (lichtpaars, vet) en **Voorraad**; onderaan **TT**, `BAR\test.teller` en `Teller - PSBAR-CAFE`. Bovenaan "Tellen" met "PSBAR-CAFE › de telling van vandaag" en rechts een zoekveld. | |
| H2 | Meteen een venster, met skeleton | Start het dashboard en kijk naar de eerste seconden. | Het venster staat er voor de producten geladen zijn: grijze balkjes met een glans in de tabel en de cijfers, de knoppen grijs. Daarna verschijnen de producten. | |
| H3 | Laden bij de eerste klik | Start als `test.manager` op PSBAR-CENTRAL en klik pas na een tijd op **Bestellen**. | Bestellen begint pas te laden bij de klik, met grijze balkjes; Voorraad liet het voorstel niet wachten. | |
| H4 | Kerncijfers | Typ op Tellen `2,5` in een cel, daarna `5`. | Eerst **Fout** 1; daarna **Fout** 0 en **Ingevuld** 1. Op Voorraad kloppen **Onder minimum** en **Nooit geteld** met de rode en grijze regels. | |
| H5 | Filterknoppen | Klik op Tellen een categorie, typ een aantal, klik **Alle**. Klik op Voorraad **Onder minimum**, en centraal een locatie. | Alleen de gekozen regels; het getypte aantal staat er nog na **Alle**. De gekozen knop is zwart. | |
| H6 | Zoekveld | Typ `cola` in het zoekveld op Tellen, ga naar Voorraad en terug. Typ op Bestellen een product en klik **Exporteren naar Excel**. | Alleen de producten met "cola"; elk tabblad onthoudt zijn eigen zoektekst. De export bevat alleen de zichtbare regels. Op Status is er geen zoekveld. | |
| H7 | Hostlijst | Open Status als `BAR\Administrator`, met PSBAR-AFD1 uit. Klik **Problemen**, dan **Alle**. Maak het venster breder en smaller. | Een kaart per host, zonder gekleurde rand; PSBAR-AFD1 bovenaan met een rode melding. **Problemen** verbergt de gezonde hosts. De kaarten volgen de breedte. | |
| H8 | Nieuw product | Klik als `test.manager` op Voorraad **+ Nieuw product**. Typ een naam, minimum `2000`, verbeter naar `48`, klik **Toevoegen**. | Een paneel rechts; bij `2000` een rode reden en **Toevoegen** grijs. Na **Toevoegen** sluit het paneel en staat het product als grijze regel in de tabel. Na `Sync-PSBarData` staat het ook op PSBAR-CAFE. | |
| H9 | Nieuw product weigeren | Voeg een product toe met een naam die al bestaat. Open daarna het dashboard als `test.teller` op PSBAR-CAFE. | Een melding met de reden; het paneel blijft open met wat je typte. Op het verbruikspunt is er geen knop **+ Nieuw product**. | |
| H10 | Snelheid meten | Op PSBAR-CAFE als `test.teller`, in PowerShell, elk drie keer: `(Measure-Command { powershell.exe -NoProfile -Command "exit" }).TotalSeconds`, `(Measure-Command { powershell.exe -NoProfile -Command "Import-Module PSBar" }).TotalSeconds` en `powershell.exe -NoProfile -Command "Import-Module PSBar; (Measure-Command { Get-PSBarStock -WarningAction SilentlyContinue }).TotalSeconds"`. Meet ook met een stopwatch de tijd tot het venster verschijnt, in 1.4.1 en in 1.5.0. | De getallen staan genoteerd. Het verschil tussen de eerste twee is de tijd om de module te laden; die bepaalt of het samenvoegen van de module nog nodig is (design.md, keuze 20). | |
