# CLAUDE.md — PSBar

Dit bestand geeft Claude Code de context en de regels voor dit project.
Lees het volledig voor je code schrijft of wijzigt.

## Project

PSBar is een PowerShell-module die een verspreide omgeving van
verbruikspunten (barlocaties) centraal beheert:

- **Uitrol** van de module en configuratie via PowerShell Remoting.
- **Autorisatie** via AD-groepen.
- **Synchronisatie** van lokale SQLite-databases naar een centrale host.
- **Geplande taken** voor terugkerende acties (zoals synchronisatie).
- **Statuscontrole** van alle locaties.

Voorraadbeheer is de data die door het systeem loopt; het is niet het doel op
zich. Het doel is het beheer en de automatisatie van de omgeving.

Dit is een schoolproject voor het vak **System Automation & Scripting**.

## Branches

- `main` bevat enkel werkende, geteste code.
- `dev` is de werkbranch. Alle ontwikkeling gebeurt hier (of in een
  featurebranch vanaf `dev`).
- `dev` wordt periodiek naar `main` gemerged, alleen als alles op `dev` werkt.
- Mergen naar `main` gebeurt altijd met `git merge --no-ff dev`, zodat elke
  merge een eigen merge-commit krijgt en zichtbaar blijft in de geschiedenis.

## Technische regels

- **Windows PowerShell 5.1.** Alle code moet werken op Windows PowerShell 5.1,
  omdat code via remoting op de servers in 5.1 draait. Geen PowerShell 7-only
  syntax, dus onder andere:
  - geen ternary operator (`$a ? $b : $c`)
  - geen null-coalescing (`??`, `??=`) of null-conditional (`?.`)
  - geen pipeline chain operators (`&&`, `||`)
  - geen `ForEach-Object -Parallel`
- **Naamgeving.** Enkel goedgekeurde werkwoorden (controleer met `Get-Verb`).
  Alle functies krijgen de prefix `PSBar` in het zelfstandig naamwoord,
  bijvoorbeeld `Get-PSBarLocation`, `Sync-PSBarDatabase`.
- **Export.** Elke publieke functie staat in een eigen bestand onder
  `PSBar/Public/` met dezelfde naam als de functie. Elke nieuwe publieke
  functie moet ook in `FunctionsToExport` in het manifest
  (`PSBar/PSBar.psd1`) komen. Geen wildcards in `FunctionsToExport`.
- **Functiestructuur.** Elke functie heeft:
  - `[CmdletBinding()]`
  - comment-based help (`.SYNOPSIS`, `.DESCRIPTION`, `.PARAMETER`,
    minstens één `.EXAMPLE`)
  - parametervalidatie waar zinvol (`[ValidateNotNullOrEmpty()]`,
    `[ValidateSet()]`, `[ValidateRange()]`, `[ValidateScript()]`, ...)
- **Uitvoer.** Geen `Write-Host` in de module. Gebruik `Write-Verbose`,
  `Write-Warning`, `Write-Error` en objectuitvoer (bv. `[PSCustomObject]`).
- **Foutafhandeling.** Gebruik `try`/`catch` met `-ErrorAction Stop` op de
  aanroepen die kunnen falen, zodat fouten ook echt in de `catch` belanden.
- **SQL.** Uitsluitend geparametriseerde queries. Nooit waarden via
  string-concatenatie of string-interpolatie in een query plaatsen.
- **Tijd en sleutels.** Alle tijdstippen in UTC (`[DateTime]::UtcNow`,
  opslag in ISO 8601). Alle sleutels zijn GUID's (`[Guid]::NewGuid()`).
- **Geheimen.** Nooit wachtwoorden in code of configuratie. Vraag ze op met
  `Get-Credential` of `Read-Host -AsSecureString`.

## Afspraken

- **Taal.** Code, commentaar en commitberichten in het Engels.
  Documentatie (`README.md`, `docs/`) in het Nederlands.
- **Commitberichten** in de vorm `type: beschrijving`, met als type een van:
  `feat`, `fix`, `test`, `docs`, `chore`, `ci`, `refactor`.
  Voorbeeld: `feat: add Get-PSBarLocation`.
- **Geen extra regels in commitberichten.** Geen `Co-Authored-By`- of
  `Claude-Session`-regels (of andere trailers die naar Claude verwijzen) in
  commitberichten of pull requests.
- **Auteur van commits.** Alle commits staan op naam van
  `MarwanMakouh <marwan.makouh@student.ehb.be>`, nooit op naam van Claude.
  Controleer voor de eerste commit van een sessie `git config user.name` en
  `git config user.email`, en stel ze zo nodig in voor deze repository:
  `git config user.name "MarwanMakouh"` en
  `git config user.email "marwan.makouh@student.ehb.be"`.
- **Kleine stappen.** Werk in kleine, afgebakende wijzigingen. Leg na elke
  wijziging in gewone taal uit wat je gemaakt hebt en waarom, zodat de student
  elke regel kan verdedigen.
- **Geen eigen commits.** Maak zelf geen commits; stel het commitbericht voor.
  De student commit zelf.

## Lab

Domein: `bar.lab`

| VM            | Rol                                         |
|---------------|---------------------------------------------|
| DC01          | Domeincontroller (AD, DNS)                  |
| PSBAR-CENTRAL | Centrale host (centrale database, beheer)   |
| PSBAR-CAFE    | Barlocatie (lokale SQLite-database)         |
| PSBAR-AFD1    | Barlocatie (lokale SQLite-database)         |

## Extra's

Het MVP is af: versie 1.0.0, tag `v1.0.0` op `main`. Vanaf nu bouwen we
extra's bovenop het MVP.

### Regels

- **Eigen branch.** Elke extra krijgt een eigen branch `extra/<naam>`, die
  vertrekt van `main`. Een afgewerkte extra gaat met
  `git merge --no-ff extra/<naam>` naar `main`, net zoals `dev` vroeger.
- **Wanneer een extra af is.** Een extra is pas af als:
  - hij tests heeft;
  - `docs/handleiding.md`, `docs/architectuur.md` en `docs/design.md`
    bijgewerkt zijn;
  - `CHANGELOG.md` er een regel over heeft.
- **`main` blijft altijd opleverbaar.** Een onafgewerkte extra wordt niet
  gemerged.
- **Het MVP blijft werken.** Een extra mag het MVP nooit breken:
  - alle bestaande tests blijven groen;
  - bestaande cmdlets blijven werken met hun huidige parameters.
- **SQL voor SQLite 3.8.8.3.** Nieuwe SQL moet werken op SQLite 3.8.8.3, de
  versie die PSSQLite op Windows PowerShell 5.1 gebruikt. Dus geen
  `ON CONFLICT DO UPDATE`, geen `VACUUM INTO`, geen window functions en geen
  `ALTER TABLE ... RENAME COLUMN`. De CI op 5.1 test dit
  (`Tests/Integration/SqliteCompatibility.Tests.ps1`).
- **Migraties.** Nieuwe migraties nummeren verder vanaf de hoogste bestaande
  in `PSBar/Data/schema`. De volgende is `005_...sql`.
- **Werk dat het lab nodig heeft.** De student kopieert de code met
  `lab/Sync-PSBarLabRepo.ps1` naar PSBAR-CENTRAL en test daar. Zeg na elke
  prompt welke labtest de student moet uitvoeren.

### Roadmap

In deze volgorde:

| Fase | Branch | Versie | Inhoud |
|---|---|---|---|
| 7 | `extra/activiteiten` | 1.1.0 | activiteitenkalender, import uit iCalendar, factoren leren met exponentiële afvlakking, voorspelling in het bestelvoorstel |
| 8 | `extra/desired-state` | 1.2.0 | driftdetectie en herstel met een resourcecontract (Get, Test, Set per resource), verbruikspunten ontdekken via een AD-groep met `[adsisearcher]` |
| 9 | `extra/gmsa` | 1.3.0 | group managed service account voor de dagelijkse run |
| 10 | `extra/dashboard` | 1.4.0 | WinForms-dashboard zonder eigen logica, omzettingen in pure functies met tests |
| 11 | `extra/html-rapport` | 1.5.0 | optioneel: zelfstandig HTML-rapport |

### Planning

- Deadline van het project: **8 januari 2027**.
- Vanaf **4 januari 2027** komt er geen nieuwe code meer bij.

## Codestop

Vanaf 4 januari 2027 geldt een codestop. Geen nieuwe functies of
dashboardwijzigingen meer. Enkel nog documentatie en echte bugfixes die de demo
breken, en die alleen na expliciete vraag van de student.
