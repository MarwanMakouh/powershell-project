# Labplan PSBar

Dit document beschrijft de testomgeving waarin PSBar ontwikkeld en getest
wordt.

## Domein en netwerk

| Instelling | Waarde |
|---|---|
| Domein | `bar.lab` |
| NetBIOS-naam | `BAR` |
| Netwerk | `10.10.10.0/24` |
| Gateway | `10.10.10.1` (de Hyper-V-host, met NAT) |
| DNS | `10.10.10.10` (DC01), op elke VM behalve DC01 zelf |

Alle VM's hangen aan hetzelfde virtuele netwerk en krijgen een vast
IP-adres.

- **Gateway:** de Hyper-V-host heeft op dat netwerk het adres `10.10.10.1`
  en vertaalt het verkeer naar buiten met NAT. Zo hebben alle VM's internet,
  bijvoorbeeld om modules uit de PowerShell Gallery te installeren. Ook
  DC01 gebruikt `10.10.10.1` als gateway.
- **DNS:** DC01 is de DNS-server voor het hele domein; zonder werkende DNS
  vinden de andere machines de domeincontroller niet en lukt de domain join
  niet. Op DC01 zelf stelt de promotie tot domeincontroller de DNS-client
  in; daar zet `Set-PSBarLabHost.ps1` geen DNS-server.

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
    │   ├── PSBar-Admins
    │   └── PSBar-Endpoints (leden: PSBAR-CAFE, PSBAR-AFD1)
    ├── OU=Users
    │   ├── test.teller   (lid van PSBar-Tellers)
    │   └── test.manager  (lid van PSBar-Managers)
    └── OU=ServiceAccounts
        ├── svc-psbar
        └── gmsa-psbar    (gMSA, lid van PSBar-Managers)
```

| Object | Doel |
|---|---|
| PSBar-Tellers | Mag voorraadtellingen en leveringen invoeren op een verbruikspunt. |
| PSBar-Managers | Mag daarnaast bestellingen beheren en rapporten opvragen. |
| PSBar-Admins | Mag PSBar uitrollen, geplande taken beheren en locaties configureren. |
| PSBar-Endpoints | De computers van de verbruikspunten, met als beschrijving de naam van de locatie (versie 1.2.0, `EndpointSource = 'ADGroup'`). |
| svc-psbar | Serviceaccount waaronder de geplande synchronisatietaak draait. |
| gmsa-psbar | Group managed service account (gMSA) voor de dagelijkse run (versie 1.3.0). Alleen PSBAR-CENTRAL mag het wachtwoord ophalen. Aangemaakt door `lab/New-PSBarLabGmsa.ps1`, niet door `Initialize-PSBarLabDirectory.ps1`. |
| test.teller, test.manager | Testgebruikers om de autorisatie te testen: één lid van PSBar-Tellers, één lid van PSBar-Managers. |

Een eigen OU-structuur houdt de PSBar-objecten gescheiden van de standaard
containers (`Users`, `Computers`), zodat ze makkelijk terug te vinden zijn en
er later eventueel een eigen groepsbeleid (GPO) op kan worden toegepast.

## Volgorde van opbouw

De volgorde is belangrijk: elke stap steunt op de vorige.

1. **OS installeren (met de hand)**
   Windows Server op alle vier de VM's; DC01 als Server Core. Geef de lokale
   Administrator op alle vier hetzelfde sterke wachtwoord. Dit is de enige
   stap die niet geautomatiseerd is.

2. **Basisconfiguratie per VM**
   Computernaam instellen, vast IP-adres, gateway (`10.10.10.1`) en DNS
   (`10.10.10.10`, niet op DC01) instellen, de PowerShell Direct-dienst
   (`vmicvmsession`) automatisch laten starten, herstarten.
   Script: `lab/Set-PSBarLabHost.ps1 -ComputerName <naam>` op elke VM.
   Cmdlets: `Rename-Computer`, `New-NetIPAddress`,
   `Set-DnsClientServerAddress`, `Enable-PSRemoting`.

3. **DC promoveren**
   Op DC01 de rol AD DS installeren en een nieuw forest `bar.lab` aanmaken.
   DNS wordt hierbij mee geïnstalleerd.
   Script: `lab/Install-PSBarLabDomain.ps1` op DC01.
   Cmdlets: `Install-WindowsFeature AD-Domain-Services -IncludeManagementTools`,
   `Install-ADDSForest`. Het DSRM-wachtwoord wordt meegegeven als
   SecureString of interactief gevraagd, en nergens opgeslagen.

4. **AD-objecten aanmaken**
   De OU's, groepen, het serviceaccount en de testgebruikers aanmaken.
   Script: `lab/Initialize-PSBarLabDirectory.ps1` op DC01, na de herstart.
   Cmdlets: `New-ADOrganizationalUnit`, `New-ADGroup`, `New-ADUser`,
   `Add-ADGroupMember`. Wachtwoorden worden meegegeven als SecureString of
   gevraagd met `Get-Credential`.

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

7. **gMSA voor de dagelijkse run (vanaf versie 1.3.0)**
   Een KDS-rootsleutel en de gMSA `gmsa-psbar` op DC01, de gMSA
   geïnstalleerd op PSBAR-CENTRAL.
   Script: `lab/New-PSBarLabGmsa.ps1` op de Hyper-V-host, zie
   [De gMSA voor de dagelijkse run](#de-gmsa-voor-de-dagelijkse-run-versie-130).
   Cmdlets: `Add-KdsRootKey`, `New-ADServiceAccount`,
   `Install-ADServiceAccount`, `Test-ADServiceAccount`.

## Aanbevolen: het hele lab in één keer met Invoke-PSBarLabSetup.ps1

`lab/Invoke-PSBarLabSetup.ps1` draait op de Hyper-V-host en brengt vier VM's
met een vers geïnstalleerde Windows Server tot een werkend domein `bar.lab`.
Het roept de losse scripts uit `lab/` aan via PowerShell Direct, in de
juiste volgorde, regelt zelf de herstarts en vraagt niets.

**Wat nog met de hand gebeurt**

- De vier VM's aanmaken in Hyper-V, met dezelfde namen als de labnamen
  (DC01, PSBAR-CENTRAL, PSBAR-CAFE, PSBAR-AFD1).
- Het virtuele netwerk met NAT op de host, met de host op `10.10.10.1`.
- **Windows Server installeren** op de vier VM's, met hetzelfde lokale
  Administrator-wachtwoord op alle vier.

**Uitvoeren** (PowerShell als administrator, in de root van de repository):

```powershell
$local  = Read-Host -Prompt 'Wachtwoord lokale Administrator van de VMs' -AsSecureString
$domain = Read-Host -Prompt 'Wachtwoord BAR\Administrator (zelfde als de lokale Administrator van DC01)' -AsSecureString
$dsrm   = Read-Host -Prompt 'DSRM-wachtwoord voor DC01' -AsSecureString
$svc    = Read-Host -Prompt 'Wachtwoord voor svc-psbar' -AsSecureString
$tel    = Read-Host -Prompt 'Wachtwoord voor test.teller' -AsSecureString
$man    = Read-Host -Prompt 'Wachtwoord voor test.manager' -AsSecureString

$setup = @{
    LocalAdminPassword     = $local
    DomainAdminPassword    = $domain
    DsrmPassword           = $dsrm
    ServiceAccountPassword = $svc
    TellerPassword         = $tel
    ManagerPassword        = $man
}
.\lab\Invoke-PSBarLabSetup.ps1 @setup -WhatIf   # eerst kijken wat er zou gebeuren
.\lab\Invoke-PSBarLabSetup.ps1 @setup           # dan echt uitvoeren
```

Het script vraagt alleen wachtwoorden; de accountnamen liggen vast:
`Administrator` (lokaal) en `BAR\Administrator` (domein). Het wachtwoord van
`BAR\Administrator` is het lokale Administrator-wachtwoord van DC01: bij de
promotie wordt dat account de domeinbeheerder.

Start je het script zonder parameters, dan vraagt PowerShell zelf om de zes
wachtwoorden (verborgen ingetypt):

```powershell
.\lab\Invoke-PSBarLabSetup.ps1
```

**Fases**

| # | Fase | Wordt overgeslagen als... |
|---|---|---|
| 0 | Voorcontrole: administrator, Hyper-V, VM's bestaan; VM's die uit staan worden gestart; beide credentials apart getest | de VM al draait |
| 1 | DC01 basisconfiguratie (`Set-PSBarLabHost.ps1`), herstart indien nodig | naam, IP, gateway en PowerShell Direct-dienst al juist |
| 2 | DC01 promoveren (`Install-PSBarLabDomain.ps1`), herstart | DC01 al domeincontroller van `bar.lab` is |
| 3 | Wachten tot `Get-ADDomain` antwoordt, maximaal 20 minuten | (altijd: het is een controle) |
| 4 | DNS-doorsturing naar 1.1.1.1 en 8.8.8.8 | beide forwarders al bestaan |
| 5 | OU's, groepen en accounts (`Initialize-PSBarLabDirectory.ps1`) | alle objecten al bestaan |
| 6 | PSBAR-CENTRAL, -CAFE, -AFD1 basisconfiguratie, daarna samen herstarten | per VM: naam, IP, gateway, DNS en PowerShell Direct-dienst al juist |
| 7 | Die drie lid maken van `bar.lab` (`Join-PSBarLabDomain.ps1`), herstarten; daarna per VM het A-record op DC01 controleren en zo nodig `Register-DnsClient` | per VM: al lid van `bar.lab`; A-record al juist |
| 8 | Controle per VM: naam, IP, lid van `bar.lab`, DNS van `bar.lab` en `powershellgallery.com`, A-record met het juiste IP op DC01 | (altijd: het is een controle) |

Na elke fase toont het script per VM een regel met `Done`, `Skipped` of
`Failed`, op het einde een samenvattende tabel. Bij een fout stopt het met de
fase en de VM die faalde; omdat elke fase eerst de toestand controleert, kan
het na het oplossen gewoon opnieuw gestart worden en gaat het verder waar
het gebleven was. Een transcript van elke uitvoering komt in `lab/logs/`
(niet in Git).

De rest van dit document beschrijft dezelfde stappen afzonderlijk: als
uitleg van wat het orkestratiescript doet, en om één stap apart te kunnen
uitvoeren.

## Uitvoeren vanaf de Hyper-V-host met PowerShell Direct (stap voor stap)

Alle scripts in `lab/` kunnen ook vanaf de Hyper-V-host uitgevoerd worden,
zonder op de VM aan te melden. PowerShell Direct (`-VMName`) praat via de
Hyper-V VM-bus met de VM, niet via het netwerk. Het werkt dus ook voordat
de VM een IP-adres of een domein heeft, en ook terwijl
`Set-PSBarLabHost.ps1` het IP-adres verandert.

Elk script aanvaardt zijn wachtwoorden en credentials als parameter en kent
een parameter om zonder vraag (niet) te herstarten. Zonder die parameters
vraagt het script er zoals vroeger om, zodat het ook lokaal op de VM werkt.

**Vereisten**

- PowerShell op de host draait **als administrator**, in de root van deze
  repository (de commando's kopiëren `.\lab\*.ps1` naar de VM).
- De VM staat aan en draait Windows Server 2016 of nieuwer.
- De namen van de VM's in Hyper-V zijn dezelfde als de labnamen (DC01,
  PSBAR-CENTRAL, PSBAR-CAFE, PSBAR-AFD1).
- PowerShell Direct vraagt altijd een account **van de VM zelf**: eerst de
  lokale beheerder, na de domain join een domeinaccount.

### 1. Hulpfuncties en credentials op de host

Deze twee functies houden de stappen kort. `Invoke-PSBarLabScript` kopieert
de labscripts naar `C:\lab` op de VM en voert er een scriptblok uit.
`Restart-PSBarLabVM` herstart een VM en wacht tot PowerShell Direct weer
antwoordt.

```powershell
function Invoke-PSBarLabScript {
    param (
        [Parameter(Mandatory = $true)] [string]$VMName,
        [Parameter(Mandatory = $true)] [pscredential]$Credential,
        [Parameter(Mandatory = $true)] [scriptblock]$ScriptBlock,
        [object[]]$ArgumentList = @()
    )
    $session = New-PSSession -VMName $VMName -Credential $Credential -ErrorAction Stop
    try {
        Invoke-Command -Session $session -ScriptBlock { $null = New-Item -Path 'C:\lab' -ItemType Directory -Force }
        Copy-Item -ToSession $session -Path '.\lab\*.ps1' -Destination 'C:\lab' -Force
        Invoke-Command -Session $session -ScriptBlock $ScriptBlock -ArgumentList $ArgumentList
    }
    finally {
        Remove-PSSession -Session $session
    }
}

function Restart-PSBarLabVM {
    param (
        [Parameter(Mandatory = $true)] [string]$VMName,
        [Parameter(Mandatory = $true)] [pscredential]$Credential
    )
    Restart-VM -Name $VMName -Force -Wait -For Heartbeat
    do {
        Start-Sleep -Seconds 5
        $answer = Invoke-Command -VMName $VMName -Credential $Credential -ScriptBlock { $env:COMPUTERNAME } -ErrorAction SilentlyContinue
    } until ($answer)
    Write-Output "$VMName is back as $answer."
}
```

De wachtwoorden worden één keer gevraagd en blijven alleen als SecureString
in het geheugen van deze PowerShell-sessie:

```powershell
$localAdmin  = Get-Credential -UserName 'Administrator' -Message 'Lokale beheerder van de VMs'
$domainAdmin = Get-Credential -UserName 'BAR\Administrator' -Message 'Domeinbeheerder (na de promotie: zelfde wachtwoord als de lokale beheerder van DC01)'
$dsrm        = Read-Host -Prompt 'DSRM-wachtwoord voor DC01' -AsSecureString
$svcPassword     = Read-Host -Prompt 'Wachtwoord voor svc-psbar' -AsSecureString
$tellerPassword  = Read-Host -Prompt 'Wachtwoord voor test.teller' -AsSecureString
$managerPassword = Read-Host -Prompt 'Wachtwoord voor test.manager' -AsSecureString
```

### 2. DC01: basisconfiguratie

```powershell
Invoke-PSBarLabScript -VMName DC01 -Credential $localAdmin -ScriptBlock {
    & C:\lab\Set-PSBarLabHost.ps1 -ComputerName DC01 -NoRestartPrompt
}
Restart-PSBarLabVM -VMName DC01 -Credential $localAdmin
```

### 3. DC01: promoveren tot domeincontroller

De promotie herstart niet zelf (`-NoRebootOnCompletion`): dat doet de host,
zodat de sessie niet halverwege wegvalt. Na de herstart is de lokale
beheerder van DC01 de domeinbeheerder `BAR\Administrator`. Active Directory
heeft na het opstarten nog even nodig; de lus wacht tot `Get-ADDomain`
antwoordt.

```powershell
Invoke-PSBarLabScript -VMName DC01 -Credential $localAdmin -ArgumentList $dsrm -ScriptBlock {
    param ($dsrmPassword)
    & C:\lab\Install-PSBarLabDomain.ps1 -SafeModeAdministratorPassword $dsrmPassword -NoRebootOnCompletion
}
Restart-PSBarLabVM -VMName DC01 -Credential $domainAdmin
do {
    Start-Sleep -Seconds 10
    $adReady = Invoke-Command -VMName DC01 -Credential $domainAdmin -ErrorAction SilentlyContinue -ScriptBlock {
        [bool](Get-ADDomain -ErrorAction SilentlyContinue)
    }
} until ($adReady)
```

### 4. DC01: OU's, groepen en accounts

```powershell
Invoke-PSBarLabScript -VMName DC01 -Credential $domainAdmin `
    -ArgumentList $svcPassword, $tellerPassword, $managerPassword -ScriptBlock {
    param ($svc, $teller, $manager)
    & C:\lab\Initialize-PSBarLabDirectory.ps1 -ServiceAccountPassword $svc -TellerPassword $teller -ManagerPassword $manager
}
```

### 5. De andere VM's: basisconfiguratie

```powershell
foreach ($vm in 'PSBAR-CENTRAL', 'PSBAR-CAFE', 'PSBAR-AFD1') {
    Invoke-PSBarLabScript -VMName $vm -Credential $localAdmin -ArgumentList $vm -ScriptBlock {
        param ($name)
        & C:\lab\Set-PSBarLabHost.ps1 -ComputerName $name -NoRestartPrompt
    }
    Restart-PSBarLabVM -VMName $vm -Credential $localAdmin
}
```

### 6. De andere VM's: lid maken van bar.lab

De sessie gebruikt nog de lokale beheerder (de VM is nog geen lid van het
domein); het domeinaccount wordt als parameter meegegeven aan
`Add-Computer`. Na de herstart antwoordt de VM op het domeinaccount.

```powershell
foreach ($vm in 'PSBAR-CENTRAL', 'PSBAR-CAFE', 'PSBAR-AFD1') {
    Invoke-PSBarLabScript -VMName $vm -Credential $localAdmin -ArgumentList $domainAdmin -ScriptBlock {
        param ($cred)
        & C:\lab\Join-PSBarLabDomain.ps1 -DomainCredential $cred -NoRestartPrompt
    }
    Restart-PSBarLabVM -VMName $vm -Credential $domainAdmin
}
```

### 7. Het lab controleren vanaf PSBAR-CENTRAL

`Test-PSBarLab.ps1` maakt vanaf PSBAR-CENTRAL zelf verbinding met de andere
machines. Omdat het script in een PowerShell Direct-sessie draait, wordt
het domeinaccount expliciet meegegeven (zie de help van `-Credential`).

```powershell
Invoke-PSBarLabScript -VMName PSBAR-CENTRAL -Credential $domainAdmin -ArgumentList $domainAdmin -ScriptBlock {
    param ($cred)
    & C:\lab\Test-PSBarLab.ps1 -Credential $cred
} | Format-Table -Property Host, Controle, Resultaat, Detail -AutoSize
```

Alle stappen zijn idempotent: wat al juist staat, wordt overgeslagen. Loopt
een stap mis, dan kan ze na het oplossen gewoon opnieuw uitgevoerd worden.

## De gMSA voor de dagelijkse run (versie 1.3.0)

Een group managed service account (gMSA) is een AD-account waarvan de
domeincontroller het wachtwoord zelf maakt en regelmatig vervangt. Alleen de
computers die in `PrincipalsAllowedToRetrieveManagedPassword` staan, mogen
het ophalen. Niemand typt of bewaart dat wachtwoord, dus een geplande taak
kan als dit account draaien zonder wachtwoord in de taak.

`lab/New-PSBarLabGmsa.ps1` zet de gMSA klaar. Het draait op de Hyper-V-host
en werkt via PowerShell Direct op DC01 en PSBAR-CENTRAL, met dezelfde
herhaalpogingen bij `PSSessionStateBroken` als de andere labscripts. Het
vraagt alleen een domeinbeheerder.

**Vereisten:** DC01 en PSBAR-CENTRAL draaien, PSBAR-CENTRAL is lid van
`bar.lab`, en `Initialize-PSBarLabDirectory.ps1` heeft de OU
`ServiceAccounts` en de groep `PSBar-Managers` gemaakt (dat doet
`Invoke-PSBarLabSetup.ps1` ook).

**Uitvoeren** (PowerShell als administrator, in de root van de repository):

```powershell
$domainAdmin = Get-Credential -UserName 'BAR\Administrator' -Message 'Domeinbeheerder'
.\lab\New-PSBarLabGmsa.ps1 -Credential $domainAdmin -WhatIf   # eerst kijken wat er zou gebeuren
.\lab\New-PSBarLabGmsa.ps1 -Credential $domainAdmin           # dan echt uitvoeren
```

**Stappen**

| # | VM | Stap | Wordt overgeslagen als... |
|---|---|---|---|
| 1 | DC01 | de dienst `kdssvc` starten als ze niet draait; KDS-rootsleutel met `Add-KdsRootKey -EffectiveTime (Get-Date).AddHours(-10)` | er al een sleutel is met een KeyId, een `EffectiveTime` in het verleden en `Test-KdsRootKey` `True`; de melding toont die KeyId en datum |
| 2 | DC01 | gMSA `gmsa-psbar` met `New-ADServiceAccount`, `-DNSHostName gmsa-psbar.bar.lab`, in `OU=ServiceAccounts,OU=PSBar`, alleen `PSBAR-CENTRAL$` mag het wachtwoord ophalen | de gMSA al bestaat met die DNS-naam en met `PSBAR-CENTRAL$`; anders wordt wat afwijkt rechtgezet |
| 3 | DC01 | `gmsa-psbar` lid van `PSBar-Managers` | hij al lid is |
| 4 | PSBAR-CENTRAL | Windows-feature `RSAT-AD-PowerShell` (de module ActiveDirectory) | ze al geïnstalleerd is |
| 5 | PSBAR-CENTRAL | `klist -li 0x3e7 purge` | `Test-ADServiceAccount` al `True` geeft |
| 6 | PSBAR-CENTRAL | `Install-ADServiceAccount gmsa-psbar` | `Test-ADServiceAccount` al `True` geeft |
| 7 | PSBAR-CENTRAL | `Test-ADServiceAccount gmsa-psbar` moet `True` geven | (altijd: het is een controle) |

Na elke stap toont het script een regel met `Done`, `Skipped`, `Failed` of
`WhatIf`, en op het einde de samenvattende tabel. Het script is idempotent:
een tweede keer uitvoeren geeft overal `Skipped`, en stap 7 `Done`.

**De KDS-rootsleutel 10 uur terug in de tijd: enkel in dit lab.** De
domeincontrollers maken de wachtwoorden van een gMSA met de
KDS-rootsleutel. Een nieuwe sleutel wordt standaard pas na 10 uur geldig,
zodat hij eerst naar alle domeincontrollers kan repliceren. Ons lab heeft
één domeincontroller, dus het script zet het begin van de geldigheid 10 uur
terug en kan meteen verder. In productie, met meer domeincontrollers, maak
je de sleutel aan en wacht je 10 uur voor je de gMSA maakt.

**Waarom `klist -li 0x3e7 purge`.** `0x3e7` is de aanmeldsessie van SYSTEM,
waarin het computeraccount `PSBAR-CENTRAL$` zijn Kerberos-tickets bewaart. Een
ticket van voor de wijziging kent de nieuwe rechten of groepen nog niet.
Door de tickets te wissen vraagt de computer nieuwe aan, zonder herstart.

**Als stap 7 faalt**, toont de fout wat je kan nakijken:

1. Op DC01: `Get-KdsRootKey` toont een sleutel met een `EffectiveTime` in
   het verleden.
2. Op DC01: `(Get-ADServiceAccount gmsa-psbar -Properties
   PrincipalsAllowedToRetrieveManagedPassword).PrincipalsAllowedToRetrieveManagedPassword`
   bevat PSBAR-CENTRAL.
3. Op PSBAR-CENTRAL: `nltest /sc_verify:bar.lab` meldt een werkend secure
   channel, en `w32tm /stripchart /computer:DC01 /samples:1` toont minder dan
   5 minuten verschil (Kerberos weigert een grotere klokafwijking).
4. Herstart PSBAR-CENTRAL, zodat het computeraccount zeker nieuwe tickets
   heeft, en voer het script opnieuw uit.
5. Faalt het alleen vanaf de Hyper-V-host, meld je dan aan op PSBAR-CENTRAL
   en voer daar `Install-ADServiceAccount gmsa-psbar` en
   `Test-ADServiceAccount gmsa-psbar` uit. Een PowerShell Direct-sessie geeft
   haar credentials mogelijk niet door aan de domeincontroller (de
   Kerberos-"second hop", zie `Test-PSBarLab.ps1`).

## Ontwikkelen en testen

De code wordt geschreven op de host en getest op PSBAR-CENTRAL, de centrale
host van het lab. De CI op GitHub test de module afzonderlijk, met mocks;
op PSBAR-CENTRAL test je ze in het echte domein.

**1. Code schrijven op de host**

In je kloon van de repository, op de branch `dev`, met je eigen editor.

**2. Eenmalig: PSBAR-CENTRAL klaarzetten**

PSBAR-CENTRAL heeft Pester 6 nodig voor de tests. PSSQLite hoeft niet
geïnstalleerd te worden: de module levert het mee in `PSBar\vendor`. Via de
NAT van de host heeft de VM internet.

```powershell
$admin = Get-Credential -UserName 'BAR\Administrator' -Message 'Beheerder op PSBAR-CENTRAL'
Invoke-Command -VMName PSBAR-CENTRAL -Credential $admin -ScriptBlock {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force | Out-Null
    Set-PSRepository -Name PSGallery -InstallationPolicy Trusted
    Install-Module -Name Pester -MinimumVersion 6.0.0 -Scope AllUsers -Force -SkipPublisherCheck
}
```

De configuratie, de databank en de Event Log-bron zet je niet met de hand
klaar: dat doet `Initialize-PSBarCentral` in stap 4, nadat de code op de VM
staat.

**3. De code naar PSBAR-CENTRAL kopiëren**

Na elke wijziging, vanaf de host (PowerShell als administrator, in de root
van de repository):

```powershell
.\lab\Sync-PSBarLabRepo.ps1 -Credential $admin
```

Dat kopieert `PSBar`, `Config`, `Tests` en `lab` via PowerShell Direct naar
`C:\PSBar` op PSBAR-CENTRAL, zonder `.git`, databases, logs en de echte
configuratie. Het kopieert alleen wat veranderd is: het vergelijkt van elk
bestand de SHA256-hash op de host met die op de VM. Een identiek bestand
blijft staan, ook de DLL van PSSQLite die een open PowerShell-sessie op de
VM vergrendeld houdt. Een bestand dat je op de host verwijderde of
hernoemde, wordt in `PSBar`, `Tests` en `lab` op de VM verwijderd. Moet een
bestand dat in gebruik is toch vervangen of verwijderd worden, dan stopt
het script met de naam van het bestand: sluit dan de PowerShell-sessies op
de VM die PSBar uit `C:\PSBar` importeerden (`Exit-PSSession`) en voer het
opnieuw uit. Op het einde toont het hoeveel bestanden gekopieerd, ongemoeid
gelaten en verwijderd werden.

**4. Eenmalig: de centrale host klaarzetten met `Initialize-PSBarCentral`**

`Initialize-PSBarCentral` is een cmdlet van de module zelf. In één keer
schrijft het `C:\ProgramData\PSBar\PSBar.config.psd1` met
`HostRole = 'Central'`, registreert het de Event Log-bron, maakt het de
centrale databank aan en laadt het eventueel leveranciers en producten uit
CSV-bestanden. Die configuratie blijft op de VM; het kopieerscript
overschrijft ze nooit.

Het inladen van de CSV-bestanden vraagt de rol Manager. `BAR\Administrator`
zit standaard in geen enkele PSBar-groep, dus voeg dat account eerst toe
aan `PSBar-Admins` (vanaf de host):

```powershell
Invoke-Command -VMName DC01 -Credential $admin -ScriptBlock {
    Add-ADGroupMember -Identity 'PSBar-Admins' -Members 'Administrator'
}
```

Een groepslidmaatschap wordt gelezen bij het aanmelden. Elke
`Invoke-Command -VMName` is een nieuwe aanmelding, dus de volgende opdracht
ziet het al.

Zet daarna de centrale host klaar, met de demo-catalogus uit
`PSBar\Data\demo` (3 leveranciers, 37 producten). Zet de eerste keer
`-WhatIf` achter de laatste regel: dan toont het wat er zou gebeuren, zonder
iets te veranderen.

```powershell
Invoke-Command -VMName PSBAR-CENTRAL -Credential $admin -ScriptBlock {
    Import-Module C:\PSBar\PSBar\PSBar.psd1 -Force
    $endpoints = @(
        @{ HostName = 'PSBAR-CAFE'; LocationName = 'Cafetaria' }
        @{ HostName = 'PSBAR-AFD1'; LocationName = 'Afdelingsbar' }
    )
    Initialize-PSBarCentral -Endpoints $endpoints `
        -SupplierCsv C:\PSBar\PSBar\Data\demo\suppliers.csv `
        -ProductCsv C:\PSBar\PSBar\Data\demo\products.csv
}
```

De uitvoer is een samenvatting: het pad van de configuratie en de
databank, de schemaversie en het aantal leveranciers en producten. Je mag
de opdracht opnieuw uitvoeren: een identieke configuratie blijft
`Unchanged` en bestaande leveranciers en producten worden overgeslagen.
Een andere configuratie (bijvoorbeeld een endpoint meer) vervang je met
`-Force`; het oude bestand blijft dan bewaard als `PSBar.config.psd1.bak`.

Zonder de rol Manager doet het de rest wel en slaat het alleen de
CSV-bestanden over, met een waarschuwing. Voeg dan je account toe aan een
PSBar-groep (zie hierboven) en voer de opdracht opnieuw uit. Een manager
kan de bestanden ook zelf inladen:

```powershell
Import-Csv -Path C:\PSBar\PSBar\Data\demo\suppliers.csv | New-PSBarSupplier
Import-Csv -Path C:\PSBar\PSBar\Data\demo\products.csv | New-PSBarProduct
```

Daarvoor zijn geen beheerdersrechten nodig, maar wel schrijfrechten op de
databank in `C:\ProgramData\PSBar\data`, en toegang tot PSBAR-CENTRAL.
In het lab heeft `test.manager` die nog niet: de databank wordt aangemaakt
door de beheerder. Gebruik daarom in het lab de eerste manier.

**5. Testen op PSBAR-CENTRAL**

Interactief, in een sessie op de VM:

```powershell
Enter-PSSession -VMName PSBAR-CENTRAL -Credential $admin
Import-Module C:\PSBar\PSBar\PSBar.psd1 -Force
Get-Command -Module PSBar
Get-PSBarConfig
Exit-PSSession
```

Of de Pester-tests, vanaf de host. De tests draaien in een nieuw
`powershell.exe` op de VM, niet rechtstreeks in de remote sessie: Pester met
mocks nest meer aanroepen dan een remote sessie toelaat
(`ScriptCallDepthException`, zie probleem 10 in
[probleemoplossing.md](probleemoplossing.md)).

```powershell
Invoke-Command -VMName PSBAR-CENTRAL -Credential $admin -ScriptBlock {
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\PSBar\Tests\Invoke-PSBarTests.ps1 -OutputPath C:\PSBar\testResults.xml
}
```

Werkt alles, dan commit je op de host en push je naar `dev`; de CI test de
module daarna nog eens op Windows PowerShell 5.1 en PowerShell 7.

**6. De barlocaties uitrollen en controleren**

`Install-PSBar` rolt de module, PSSQLite, de configuratie en de catalogus
uit naar PSBAR-CAFE en PSBAR-AFD1; `Test-PSBarEndpoint` controleert daarna
hun status. Beide draaien op PSBAR-CENTRAL. Dat kan gewoon in een sessie
vanaf de host: vanuit `Enter-PSSession -VMName` werkt de verbinding naar de
barlocaties (er is geen double-hopprobleem).

```powershell
Enter-PSSession -VMName PSBAR-CENTRAL -Credential $admin
Import-Module C:\PSBar\PSBar\PSBar.psd1 -Force
Install-PSBar -WhatIf
Install-PSBar | Format-Table HostName, Status, PreviousVersion, Version, DurationSeconds, Message -AutoSize -Wrap
Test-PSBarEndpoint | Format-List
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Import-Module Pester -MinimumVersion 6.0.0; Invoke-Pester -Path C:\PSBar\Tests\Lab -TagFilter Lab -Output Detailed"
Exit-PSSession
```

De eerste keer geeft `Install-PSBar` `Installed`, de tweede keer
`UpToDate`. `Test-PSBarEndpoint` hoort voor beide barlocaties `Healthy` te
geven, zonder Issues. Alleen een melding die begint met `Sync:` is normaal
zolang een barlocatie nog nooit gesynchroniseerd is; die verdwijnt na de
eerste `Sync-PSBarData`. De Lab-tests passen het lab echt aan: ze installeren
PSBar op de barlocaties.

Wat je hierbij kan tegenkomen:

- **De eerste verbinding duurt lang.** De eerste keer dat een account zich
  via het netwerk aanmeldt op een barlocatie, maakt Windows er een
  gebruikersprofiel aan. Dat duurt 30 à 40 seconden; daarna gaat het in
  enkele seconden.
- **`ServerNotTrusted` op de host.** `Invoke-Command -ComputerName` vanaf de
  host faalt, omdat de host niet in `bar.lab` zit en Kerberos dus niet
  werkt. Dat is normaal: wijzig TrustedHosts niet, maar werk vanaf de host
  met PowerShell Direct (`-VMName`) of vanuit een sessie op PSBAR-CENTRAL.
- **Een kopie die afbreekt met een onleesbare melding.** Met dynamisch
  geheugen geeft Hyper-V een VM soms veel minder dan de 2 GB uit de tabel
  hierboven (in het lab kreeg PSBAR-CAFE 1,2 GB, waarvan 200 MB vrij).
  Tijdens het kopiëren kan het WinRM-proces op de VM dan wegvallen.
  `Install-PSBar` probeert het kopiëren daarom één keer opnieuw. Faalt het
  toch, voer `Install-PSBar -ComputerName <host>` dan opnieuw uit, of geef
  de VM meer geheugen (de VM moet daarvoor uit):

  ```powershell
  Stop-VM -Name PSBAR-CAFE
  Set-VMMemory -VMName PSBAR-CAFE -DynamicMemoryEnabled $true -MinimumBytes 2GB -StartupBytes 2GB -MaximumBytes 4GB
  Start-VM -Name PSBAR-CAFE
  ```

  Bekijk met `Get-VM | Select-Object Name, MemoryAssigned, MemoryDemand`
  hoeveel geheugen elke VM krijgt.
- **Een lege catalogus op de barlocaties.** Geeft `Install-PSBar`
  `Product 0 new`, dan is de centrale databank leeg: de CSV-bestanden zijn
  bij `Initialize-PSBarCentral` overgeslagen, omdat je account toen nog
  niet in `PSBar-Admins` zat (zie stap 4). Voer `Initialize-PSBarCentral`
  opnieuw uit en daarna `Install-PSBar -Force`: zonder `-Force` geeft een
  barlocatie met dezelfde versie `UpToDate`, en wordt de catalogus niet
  opnieuw gestuurd. De catalogus gaat alleen mee bij een installatie;
  latere wijzigingen komen er via de synchronisatie.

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
