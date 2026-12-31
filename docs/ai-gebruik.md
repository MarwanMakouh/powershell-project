# Gebruik van AI

## Welke tools

- **Claude:** gebruikt voor het uitwerken van de architectuur, het samenstellen van het project en het bepalen van de beste technische keuzes. Daarnaast heb ik Claude gebruikt om tests te maken, de UI te verbeteren, fouten te debuggen en te helpen bij het opzetten van de CI-pipeline. Claude schreef ook een groot deel van de documentatie in de map `docs/`. Voor delen van de analyse heb ik antwoorden van Claude op mijn vragen als basis gebruikt.
- **ChatGPT:** gebruikt om teksten te verbeteren, te herschrijven en duidelijker en menselijker te formuleren.

Ik heb AI ook gebruikt tijdens het opstellen van het projectvoorstel en de planning. AI hielp me om het projectidee verder uit te werken, keuzes te maken en de planning vorm te geven. Het gebruik van AI beperkte zich dus niet enkel tot de code.

## Hoe ik werkte

Ik heb alle fases van het project samen met Claude gepland. Tijdens elke fase vroeg ik regelmatig of er een betere manier was om iets te implementeren dan de aanpak die we op dat moment gebruikten. Claude hielp me bij het programmeren, het maken van functies en het schrijven van tests. Ik controleerde de resultaten zelf door elke test uit te voeren op mijn VM's. Zo bleef ik zelf betrokken bij het ontwikkelproces en controleerde ik of alles correct werkte.

Ik heb een `CLAUDE.md`-bestand gemaakt als een soort guardrail, zodat Claude tijdens het hele project op de juiste manier te werk ging. Het bestand bevatte onder andere:

- de roadmap, zodat Claude wist in welke fase van het project ik zat
- de planning die ik volgde
- de regels rond het mergen en aanpassen van code
- een duidelijke afbakening tussen de MVP en de extra functionaliteiten
- mijn domeinconfiguratie
- technische regels en afspraken waaraan Claude zich moest houden

Op die manier had Claude steeds de nodige context en kon het beter rekening houden met de gemaakte afspraken.

## Wat ik zelf deed

Ik heb zelf het onderwerp van het project gekozen en het project bijgestuurd waar nodig. Ook de belangrijkste keuzes rond de architectuur en de gebruikte technologieën heb ik zelf gemaakt. De ideeën voor de extra functionaliteiten kwamen eveneens van mij. Daarnaast heb ik zelf beslist om fase 11 niet meer uit te voeren.

Ik heb zelf het volledige lab in Hyper-V opgezet en de verschillende VM's geïnstalleerd en geconfigureerd. Daarnaast heb ik de tests en experimenten zelf uitgevoerd in het lab om te controleren of alles correct werkte.

Tijdens het project heb ik verschillende problemen opgespoord en opgelost:

- tests die niet slaagden en waarbij ik moest zoeken naar de oorzaak
- problemen met de communicatie tussen verschillende onderdelen van het project
- problemen met de netwerkconfiguratie van de VM's

Bij het opsporen en oplossen van deze problemen heb ik waar nodig hulp van Claude gebruikt, maar ik heb de problemen zelf getest en gecontroleerd in mijn lab.

## Waar AI fout zat

Er waren momenten waarop de tests van Claude slaagden, maar de functionaliteit in de praktijk toch niet correct werkte. Dit merkte ik vooral tijdens het uitvoeren van de applicatie op mijn VM's. Een voorbeeld hiervan was het lokaal opslaan van gegevens: hoewel de tests slaagden, werkte dit niet zoals verwacht op de VM's. Hierdoor merkte ik dat geslaagde tests niet altijd garandeerden dat alles in de praktijk correct werkte.

Claude kon de VM's niet zelfstandig configureren en de tests niet zelf uitvoeren in mijn Hyper-V-lab. Dit moest ik zelf doen. Ik was dus verantwoordelijk voor het configureren van de VM's en het controleren of de applicatie en de functionaliteiten correct werkten in de praktijk.

## Begrijpen wat ik indien

Uitleg was standaard opgenomen in mijn `CLAUDE.md`, waardoor Claude bij zijn antwoorden en codewijzigingen telkens uitleg moest geven. Daarnaast las ik ongeveer 90% van de code die Claude maakte. Zo kon ik begrijpen wat er veranderde en controleren of de code correct was.

Ik zorgde ervoor dat ik de code begreep door de code zelf te lezen en de uitleg van Claude te bekijken.

## Terugblik

Het grootste voordeel van AI was dat ik veel tijd kon besparen tijdens het programmeren. Daarnaast kon ik problemen sneller oplossen en kreeg ik hulp bij het maken van technische keuzes en het uitwerken van de architectuur. Hierdoor kon ik efficiënter werken en sneller vooruitgang boeken met PSBar.

Het grootste risico was dat AI code kon maken die ik niet volledig begreep of verkeerde oplossingen kon voorstellen. Daarom was het belangrijk om de code zelf te lezen, de uitleg van Claude te bekijken en alles voldoende te testen. AI kan namelijk fouten maken, ook wanneer een oplossing op het eerste gezicht correct lijkt.

Ik zou opnieuw met AI werken, omdat het veel voordelen biedt tijdens het ontwikkelen. Wat ik wel anders zou doen, is de code vaker zelf controleren. Zo kan ik beter begrijpen wat er precies verandert en sneller fouten ontdekken die AI mogelijk over het hoofd ziet.
