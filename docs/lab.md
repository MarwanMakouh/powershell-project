# Labplan PSBar

Dit document beschrijft de testomgeving waarin PSBar ontwikkeld en getest
wordt.

## Domein en netwerk

| Instelling | Waarde |
|---|---|
| Domein | `bar.lab` |
| NetBIOS-naam | `BAR` |
| Netwerk | `10.10.10.0/24` |
| Gateway | `10.10.10.10` (DC01) |
| DNS | `10.10.10.10` (DC01) |

Alle VM's hangen aan hetzelfde interne netwerk en krijgen een vast IP-adres.
DC01 is de DNS-server voor het hele domein; zonder werkende DNS vinden de
andere machines de domeincontroller niet en lukt de domain join niet.

DC01 is ook de gateway. Moeten de VM's internet hebben (bv. om modules uit
de PowerShell Gallery te installeren), dan krijgt DC01 een tweede
netwerkkaart naar buiten en routeert hij het verkeer met NAT (rol Remote
Access / RRAS). Zonder internet zijn de modules offline mee te nemen.

## Virtuele machines

| VM | IP-adres | Rol | Installatie | RAM |
|---|---|---|---|---|
| DC01 | 10.10.10.10 | AD DS en DNS | Server Core | 2 GB |
| PSBAR-CENTRAL | 10.10.10.20 | Centrale host en beheerstation | naar keuze | 2 GB |
| PSBAR-CAFE | 10.10.10.31 | Verbruikspunt cafetaria | naar keuze | 2 GB |
| PSBAR-AFD1 | 10.10.10.32 | Verbruikspunt afdelingsbar | naar keuze | 2 GB |

Totaal: 8 GB RAM voor de VM's, plus wat de host zelf nodig heeft.

- **DC01** draait Server Core: geen grafische schil, dus minder geheugen,
  minder updates en een kleiner aanvalsoppervlak. Beheer gebeurt op afstand
  vanaf PSBAR-CENTRAL.
- **PSBAR-CENTRAL** bevat de centrale database en is het beheerstation:
  vanaf hier worden de module uitgerold, de synchronisatie gestart en de
  status gecontroleerd.
- **PSBAR-CAFE** en **PSBAR-AFD1** zijn de verbruikspunten, elk met een eigen
  lokale SQLite-database.

## AD-objecten

```
bar.lab
└── OU=PSBar
    ├── OU=Groups
    │   ├── PSBar-Tellers
    │   ├── PSBar-Managers
    │   └── PSBar-Admins
    ├── OU=Users
    │   ├── test.teller   (lid van PSBar-Tellers)
    │   └── test.manager  (lid van PSBar-Managers)
    └── OU=ServiceAccounts
        └── svc-psbar
```

| Object | Doel |
|---|---|
| PSBar-Tellers | Mag voorraadtellingen en leveringen invoeren op een verbruikspunt. |
| PSBar-Managers | Mag daarnaast bestellingen beheren en rapporten opvragen. |
| PSBar-Admins | Mag PSBar uitrollen, geplande taken beheren en locaties configureren. |
| svc-psbar | Serviceaccount waaronder de geplande synchronisatietaak draait. |
| test.teller, test.manager | Testgebruikers om de autorisatie te testen: één lid van PSBar-Tellers, één lid van PSBar-Managers. |

Een eigen OU-structuur houdt de PSBar-objecten gescheiden van de standaard
containers (`Users`, `Computers`), zodat ze makkelijk terug te vinden zijn en
er later eventueel een eigen groepsbeleid (GPO) op kan worden toegepast.

## Volgorde van opbouw

De volgorde is belangrijk: elke stap steunt op de vorige.

1. **OS installeren**
   Windows Server op alle vier de VM's; DC01 als Server Core.

2. **Basisconfiguratie per VM**
   Computernaam instellen, vast IP-adres, gateway en DNS (`10.10.10.10`)
   instellen, tijdzone controleren, herstarten.
   Script: `lab/Set-PSBarLabHost.ps1 -ComputerName <naam>` op elke VM.
   Cmdlets: `Rename-Computer`, `New-NetIPAddress`,
   `Set-DnsClientServerAddress`, `Enable-PSRemoting`.

3. **DC promoveren**
   Op DC01 de rol AD DS installeren en een nieuw forest `bar.lab` aanmaken.
   DNS wordt hierbij mee geïnstalleerd.
   Script: `lab/Install-PSBarLabDomain.ps1` op DC01.
   Cmdlets: `Install-WindowsFeature AD-Domain-Services -IncludeManagementTools`,
   `Install-ADDSForest`. Het DSRM-wachtwoord wordt interactief gevraagd en
   nergens opgeslagen.

4. **AD-objecten aanmaken**
   De OU's, groepen, het serviceaccount en de testgebruikers aanmaken.
   Script: `lab/Initialize-PSBarLabDirectory.ps1` op DC01, na de herstart.
   Cmdlets: `New-ADOrganizationalUnit`, `New-ADGroup`, `New-ADUser`,
   `Add-ADGroupMember`. Wachtwoorden worden gevraagd met `Get-Credential`.

5. **Domein joinen**
   PSBAR-CENTRAL, PSBAR-CAFE en PSBAR-AFD1 lid maken van `bar.lab`.
   Script: `lab/Join-PSBarLabDomain.ps1` op elk van die drie VM's.
   Cmdlet: `Add-Computer -DomainName bar.lab -Credential (Get-Credential)`.

6. **WinRM verifiëren**
   Vanaf PSBAR-CENTRAL controleren dat remoting naar elke machine werkt.
   Op Windows Server staat WinRM standaard aan; binnen het domein werkt
   Kerberos-authenticatie zonder extra configuratie.
   Cmdlets: `Test-WSMan -ComputerName PSBAR-CAFE`,
   `Invoke-Command -ComputerName PSBAR-CAFE -ScriptBlock { $env:COMPUTERNAME }`.
   Script: `lab/Test-PSBarLab.ps1` op PSBAR-CENTRAL controleert het hele lab
   (DNS, WinRM, remoting, domeinlidmaatschap en de AD-objecten).

## Fallback: te weinig geheugen

Als de host niet genoeg geheugen heeft voor vier VM's, kunnen **DC01 en
PSBAR-CENTRAL samengevoegd worden** tot één machine. Het lab heeft dan drie
VM's en 6 GB RAM nodig. De centrale database en het beheerstation draaien
dan op de domeincontroller.

**Dit is in productie geen goede praktijk**, omdat:

- **Beveiliging.** Een domeincontroller is de meest gevoelige machine van
  het netwerk: wie hem overneemt, beheert het hele domein. Extra software,
  een database en een serviceaccount op die machine vergroten het
  aanvalsoppervlak. Een lek in PSBar wordt dan meteen een lek in het domein.
- **Rechten.** Een domeincontroller heeft geen lokale gebruikers of groepen.
  Wie lokaal beheerder moet zijn op de centrale host, wordt op een DC
  feitelijk domeinbeheerder. Ook `svc-psbar` zou rechten op de DC nodig
  hebben.
- **Beschikbaarheid.** Een fout, update of herstart van PSBar legt dan ook
  aanmelding en DNS voor het hele netwerk plat (en omgekeerd).
- **Prestaties.** AD, DNS en de centrale database concurreren om dezelfde
  CPU, schijf en geheugen.

In het lab is dit een aanvaardbaar compromis: er zijn geen echte gebruikers
of gegevens, en de werking van PSBar zelf verandert niet. De code blijft
naar `PSBAR-CENTRAL` verwijzen via de configuratie, zodat terugkeren naar
vier VM's enkel een configuratiewijziging is.
