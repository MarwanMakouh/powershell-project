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
