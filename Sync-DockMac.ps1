#Requires -RunAsAdministrator
<#
  Copie la MAC Ethernet integree du PC sur la carte reseau de la station
  (Dell, HP, Lenovo, Realtek, ASIX, DisplayLink, Microsoft, Apple, D-Link).
  Informations seulement : .\Sync-DockMac.ps1 -Info
  Test sans modification : .\Sync-DockMac.ps1 -WhatIf
  Appliquer une fois     : .\Sync-DockMac.ps1
  Automatiser            : .\Sync-DockMac.ps1 -Install
  Desinstaller la tache  : .\Sync-DockMac.ps1 -Uninstall
  Restaurer la MAC d'origine de la station branchee : .\Sync-DockMac.ps1 -Restore
  Carte non detectee     : ajouter -Adapter "Ethernet 2" (nom affiche par Get-NetAdapter)
  PC sans port Ethernet  : ajouter -Mac AABBCCDDEEFF (une valeur unique par PC)
  Journal (sauf -Info et -WhatIf) : C:\ProgramData\Sync-DockMac\journal.txt
#>
# ---------------------------------------------------------------------------
# Parametres
# SupportsShouldProcess ajoute -WhatIf : chaque modification protegee par
# ShouldProcess est alors seulement annoncee, pas executee.
# ---------------------------------------------------------------------------
[CmdletBinding(SupportsShouldProcess)]
param([switch]$Install, [switch]$Uninstall, [switch]$Restore, [switch]$Info, [string]$Mac, [string]$Adapter)

# Sans ce reglage, beaucoup d'erreurs laissent le script continuer (et try/catch ne les voit pas)
$ErrorActionPreference = 'Stop'
echo '[..] Demarrage de Sync-DockMac'
# Ce nom unique sert a la tache planifiee, aux dossiers et a la cle de registre
$task = 'Sync-DockMac'
$dir  = Join-Path $env:ProgramFiles $task

# ---------------------------------------------------------------------------
# Journal
# ---------------------------------------------------------------------------
# Journal discret : un lancement ou il n'y a rien a faire n'ecrit rien.
# Les lignes de contexte sont gardees en memoire et ecrites seulement si le script
# agit ou rencontre un probleme (-Important). Au-dela de 256 Ko, l'ancien journal est garde a part.
$logDir = Join-Path $env:ProgramData $task
$log    = Join-Path $logDir 'journal.txt'
$noLog  = $Info -or $WhatIfPreference
$logBuf = New-Object System.Collections.Generic.List[string]
$logOn  = $false
# Ajoute une ligne au journal (en memoire, puis sur disque des qu'une ligne est importante)
function Write-Journal($msg, [switch]$Important) {
    if ($script:noLog) { return }
    $script:logBuf.Add("$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') | $msg")
    if ($Important) { $script:logOn = $true }
    if (-not $script:logOn) { return }
    try {
        if (-not (Test-Path $logDir)) { New-Item $logDir -ItemType Directory -Force | Out-Null }
        if ((Test-Path $log) -and (Get-Item $log).Length -gt 256KB) {
            Move-Item $log (Join-Path $logDir 'journal.ancien.txt') -Force
        }
        Add-Content -LiteralPath $log -Value $script:logBuf
    } catch { }   # Un journal impossible a ecrire ne doit pas empecher la reparation
    $script:logBuf.Clear()
}
# Toute erreur qui arrete le script est notee dans le journal
trap {
    Write-Journal "ERREUR : $($_.Exception.Message)" -Important
    break   # Le script s'arrete quand meme : l'erreur n'est pas masquee
}
Write-Journal "--- Lancement (compte $env:USERNAME)"

# ---------------------------------------------------------------------------
# Controle des valeurs saisies
# ---------------------------------------------------------------------------
if ($Mac) {
    # Retire les separateurs (: - . espaces) pour accepter toutes les ecritures courantes
    $Mac = ($Mac -replace '[^0-9A-Fa-f]', '').ToUpper()
    # Doit etre une adresse unicast non nulle de 12 caracteres hexadecimaux
    # (un 2e caractere pair signifie unicast ; impair = adresse de groupe, interdite sur une carte)
    if ($Mac -notmatch '^[0-9A-F][02468ACE][0-9A-F]{10}$' -or $Mac -eq '000000000000') {
        throw 'Adresse MAC invalide.'
    }
}

# Le nom de carte est recopie dans la ligne de commande de la tache, executee par SYSTEM :
# on refuse les caracteres qui permettraient d'y glisser autre chose
if ($Adapter -match '["`$%]') { throw 'Nom de carte invalide.' }

# ---------------------------------------------------------------------------
# Recuperation d'une carte restee desactivee
# Avant de desactiver une carte, le script note son nom dans le registre. La note
# est effacee apres la reactivation : si elle est encore la, le lancement precedent
# a ete coupe en route (arret du PC, tache interrompue...).
#   Reactiver        : carte eteinte pour lui faire lacher l'adresse IP
#   ReactiverStation : carte en cours de redemarrage
# ---------------------------------------------------------------------------
$regKey = "HKLM:\SOFTWARE\$task"
# Rallume une carte restee eteinte si un lancement precedent a ete interrompu
if (-not $Info -and -not $WhatIfPreference) {
    $marks = Get-ItemProperty $regKey -ErrorAction SilentlyContinue
    foreach ($mark in 'Reactiver', 'ReactiverStation') {
        $left = $marks.$mark
        if (-not $left) { continue }
        # Carte absente (station debranchee) : on garde la note pour un prochain lancement
        if (-not (Get-NetAdapter -Name $left -ErrorAction SilentlyContinue)) { continue }
        echo "[..] Rallumage de $left (lancement precedent interrompu)"
        Write-Journal "Rallumage de $left, restee eteinte par un lancement interrompu" -Important
        Enable-NetAdapter -Name $left -Confirm:$false -ErrorAction SilentlyContinue
        # La note n'est effacee que si la carte est vraiment rallumee
        $card = Get-NetAdapter -Name $left -ErrorAction SilentlyContinue
        if ($card -and "$($card.Status)" -ne 'Disabled') { Remove-ItemProperty $regKey -Name $mark }
    }
}

# ---------------------------------------------------------------------------
# Desinstallation (-Uninstall) : supprime la tache planifiee
# ---------------------------------------------------------------------------
if ($Uninstall) {
    echo '[..] Suppression de la tache planifiee'
    if ($PSCmdlet.ShouldProcess($task, 'Supprimer la tache planifiee')) {
        Unregister-ScheduledTask -TaskName $task -Confirm:$false
        echo '[OK] Tache supprimee'
        Write-Journal 'Tache automatique supprimee (-Uninstall)' -Important
    }
    return
}

# ---------------------------------------------------------------------------
# Installation (-Install) : copie le script et cree la tache planifiee
# ---------------------------------------------------------------------------
if ($Install) {
    if ($PSCmdlet.ShouldProcess($task, 'Installer la tache planifiee')) {
        # Program Files n'est modifiable que par un administrateur : important,
        # car la tache executera ce fichier avec le compte SYSTEM
        echo "[..] Creation du dossier $dir"
        New-Item $dir -ItemType Directory -Force | Out-Null
        $dest = Join-Path $dir 'Sync-DockMac.ps1'
        echo "[..] Copie du script vers $dest"
        # Evite de copier le fichier sur lui-meme si on reinstalle depuis la copie installee
        if ($PSCommandPath -ne $dest) { Copy-Item $PSCommandPath $dest -Force }
        # -Mac et -Adapter sont repris dans la tache pour s'appliquer a chaque lancement
        $arg = "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$dest`""
        if ($Mac) { $arg += " -Mac $Mac" }
        if ($Adapter) { $arg += " -Adapter `"$Adapter`"" }
        echo '[..] Preparation des declencheurs : demarrage, session, connexion reseau, conflit d''IP, sortie de veille'
        $action = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -Argument $arg
        # New-ScheduledTaskTrigger ne sait pas creer un declencheur sur evenement : on le construit a la main
        $evt = New-CimInstance -ClientOnly -CimClass (
            Get-CimClass -Namespace Root/Microsoft/Windows/TaskScheduler -ClassName MSFT_TaskEventTrigger)
        $evt.Enabled = $true
        # Un seul declencheur sur evenements :
        #  - connexion reseau (NetworkProfile 10000)
        #  - conflit d'adresse IP signale par Windows (Dhcp-Client 50068 : "l'adresse ... existe deja")
        #  - sortie de veille (Kernel-Power 507 : veille moderne, Power-Troubleshooter 1 : veille classique)
        $evt.Subscription = '<QueryList><Query Id="0">' +
            '<Select Path="Microsoft-Windows-NetworkProfile/Operational">*[System[EventID=10000]]</Select>' +
            '<Select Path="Microsoft-Windows-Dhcp-Client/Admin">*[System[EventID=50068]]</Select>' +
            '<Select Path="System">*[System[Provider[@Name=''Microsoft-Windows-Kernel-Power''] and EventID=507]]</Select>' +
            '<Select Path="System">*[System[Provider[@Name=''Microsoft-Windows-Power-Troubleshooter''] and EventID=1]]</Select>' +
            '</Query></QueryList>'
        $triggers  = @((New-ScheduledTaskTrigger -AtStartup), (New-ScheduledTaskTrigger -AtLogOn), $evt)
        # S-1-5-18 = compte SYSTEM (cet identifiant ne depend pas de la langue de Windows)
        $principal = New-ScheduledTaskPrincipal -UserId 'S-1-5-18' -LogonType ServiceAccount -RunLevel Highest
        # Doit aussi tourner sur batterie. Queue : pas deux executions en meme temps sur les cartes
        $settings  = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -MultipleInstances Queue
        echo '[..] Enregistrement de la tache (compte SYSTEM)'
        Register-ScheduledTask -TaskName $task -Action $action -Trigger $triggers -Principal $principal -Settings $settings -Force | Out-Null
        Write-Host 'Tache installee.'
        Write-Journal "Tache automatique installee (-Install) $(if ($Mac) { "-Mac $Mac " })$(if ($Adapter) { "-Adapter $Adapter" })" -Important
        Write-Host "Journal : $log"
    }
    return
}

# ---------------------------------------------------------------------------
# Affichage des informations (utile au diagnostic ; -Info s'arrete apres)
# ---------------------------------------------------------------------------
# Affiche un titre de rubrique
function Title($t) { Write-Host "`n=== $t ===" -ForegroundColor Cyan }
# Affiche une ligne "libelle : valeur" avec des colonnes alignees
function Line($k, $v) { Write-Host ('  {0,-22}: {1}' -f $k, $v) }
# Une information illisible ne doit jamais bloquer le script
function Try-Info([scriptblock]$b) {
    try { & $b } catch { Write-Host "  (information indisponible : $($_.Exception.Message))" -ForegroundColor DarkYellow }
}
# Affiche le detail d'une carte reseau
function Show-Adapter($n) {
    Line 'Nom' $n.Name
    Line 'Carte' $n.InterfaceDescription
    Line 'Etat / vitesse' "$($n.Status) / $($n.LinkSpeed)"
    Line 'MAC actuelle' $n.MacAddress
    Line 'MAC d''usine' $n.PermanentAddress
    Line 'Type de lien' $n.PhysicalMediaType
    Line 'Pilote' "$($n.DriverProvider) $($n.DriverVersion) ($($n.DriverDate))"
    Line 'Identifiant materiel' $n.PnPDeviceID
    $ip = @(Get-NetIPAddress -InterfaceIndex $n.ifIndex -ErrorAction SilentlyContinue | ForEach-Object { "$($_.IPAddress)/$($_.PrefixLength)" })
    Line 'Adresses IP' ($ip -join ', ')
    $gw = @(Get-NetRoute -InterfaceIndex $n.ifIndex -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | ForEach-Object NextHop)
    Line 'Passerelle' ($gw -join ', ')
    $dns = @(Get-DnsClientServerAddress -InterfaceIndex $n.ifIndex -ErrorAction SilentlyContinue | ForEach-Object ServerAddresses)
    Line 'DNS' ($dns -join ', ')
    # NetworkAddress = reglage du pilote qui force une MAC ("non defini" : MAC d'usine utilisee)
    $kw = Get-NetAdapterAdvancedProperty -Name $n.Name -RegistryKeyword NetworkAddress -AllProperties -ErrorAction SilentlyContinue
    Line 'NetworkAddress' $(if ($kw) { "$($kw.RegistryValue)" } else { 'non defini' })
    Write-Host ''
}

Title 'ORDINATEUR'
Try-Info {
    $cs = Get-CimInstance Win32_ComputerSystem; $bios = Get-CimInstance Win32_BIOS; $os = Get-CimInstance Win32_OperatingSystem
    Line 'Date' (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
    Line 'Nom du PC' $env:COMPUTERNAME
    Line 'Fabricant' $cs.Manufacturer
    Line 'Modele' $cs.Model
    Line 'Numero de serie' $bios.SerialNumber
    Line 'BIOS' "$($bios.SMBIOSBIOSVersion) ($($bios.ReleaseDate))"
    Line 'Windows' "$($os.Caption) $($os.Version)"
    Line 'PowerShell' $PSVersionTable.PSVersion
}
Title 'TACHE AUTOMATIQUE'
Try-Info {
    $t = Get-ScheduledTask -TaskName $task -ErrorAction SilentlyContinue
    if ($t) {
        $ti = $t | Get-ScheduledTaskInfo
        Line 'Etat' $t.State
        Line 'Derniere execution' $ti.LastRunTime
        Line 'Dernier resultat' "$($ti.LastTaskResult) (0 = succes)"
    } else { Write-Host '  Non installee' }
}

echo '[..] Lecture des cartes reseau'
# -Physical : ignore les cartes virtuelles
$nics = @(Get-NetAdapter -Physical)
echo "[OK] $($nics.Count) carte(s) lue(s)"
Title "CARTES RESEAU ($($nics.Count))"
foreach ($n in $nics) { Try-Info { Show-Adapter $n } }
Title 'PERIPHERIQUES DELL / HP / LENOVO BRANCHES'
Try-Info {
    # VID = code USB du fabricant. Montre si la station est vue, meme sans carte reseau reconnue
    Get-PnpDevice -PresentOnly | Where-Object InstanceId -match 'VID_(413C|03F0|17EF)' |
        ForEach-Object { Write-Host "  $($_.FriendlyName)  [$($_.InstanceId)]" }
}
if ($Info) { return }
# ---------------------------------------------------------------------------
# Detection de la carte de la station
# ---------------------------------------------------------------------------
Title 'CHOIX DE LA CARTE'
echo '[..] Recherche de la carte de la station'
# Carte USB d'un des fabricants connus, par code USB, dans l'ordre : Dell, HP, Lenovo,
# Realtek, ASIX, DisplayLink, Microsoft, Apple, D-Link
$vendors = '^USB\\VID_(413C|03F0|17EF|0BDA|0B95|17E9|045E|05AC|2001)&'
# Ecarte le Wi-Fi et le Bluetooth
$wired = @($nics | Where-Object { "$($_.PhysicalMediaType)" -notmatch '802\.11|Wireless|Bluetooth' })
# -Adapter remplace la detection automatique
if ($Adapter) {
    $dock = @($wired | Where-Object { $_.Name -eq $Adapter })
} else {
    $dock = @($wired | Where-Object { $_.PnPDeviceID -match $vendors -and $_.Status -ne 'Disabled' })
}
# Pas de station : cas normal (PC portable utilise seul), ce n'est pas une erreur
if ($dock.Count -eq 0) {
    Write-Host 'Aucune carte de station detectee.'
    Write-Journal 'Aucune station ni adaptateur detecte : rien a faire'
    return
}
# Plusieurs candidates : on refuse de choisir au hasard
if ($dock.Count -gt 1) { throw "Plusieurs cartes possibles ($(($dock | ForEach-Object Name) -join ', ')) : precisez -Adapter." }
$dock = $dock[0]
Line 'Station' "$($dock.Name) - $($dock.InterfaceDescription)"
Write-Journal "Station : $($dock.Name) - $($dock.InterfaceDescription) - $($dock.Status) - MAC $($dock.MacAddress)"

# ---------------------------------------------------------------------------
# Restauration (-Restore)
# Attention : reinitialise TOUTES les proprietes avancees de la carte, pas seulement la MAC.
# ---------------------------------------------------------------------------
if ($Restore) {
    echo '[..] Restauration des reglages de la carte'
    if ($PSCmdlet.ShouldProcess($dock.Name, 'Restaurer la MAC d origine')) {
        Reset-NetAdapterAdvancedProperty -Name $dock.Name -DisplayName '*' -Confirm:$false
        Write-Host 'Proprietes avancees de la carte reinitialisees (MAC comprise).'
        Write-Journal "Adresse d'origine remise sur $($dock.Name) (-Restore)" -Important
    }
    return
}

# ---------------------------------------------------------------------------
# Port Ethernet integre du PC
# Integre = branche sur le bus PCI (pas en USB) et de type Ethernet filaire (802.3).
# ---------------------------------------------------------------------------
echo '[..] Recherche du port Ethernet du PC'
$internal = @($nics | Where-Object { $_.Name -ne $dock.Name -and $_.PnPDeviceID -like 'PCI\*' -and "$($_.PhysicalMediaType)" -eq '802.3' })
echo "[OK] $($internal.Count) port(s) Ethernet interne(s)"

# ---------------------------------------------------------------------------
# Fonctions de reparation de l'adresse IP
# ---------------------------------------------------------------------------
# Teste une condition chaque seconde, et s'arrete des qu'elle est vraie (ou apres le delai).
# Evite les longues pauses fixes. Renvoie vrai ou faux.
function Wait-Until([int]$Seconds, [scriptblock]$Test) {
    for ($i = 0; $i -lt $Seconds; $i++) {
        if (& $Test) { return $true }
        Start-Sleep -Seconds 1
    }
    return [bool](& $Test)
}
# Renvoie les adresses IPv4 reellement utilisables d'une carte.
# 169.254.x.x = adresse de secours quand le DHCP n'a pas repondu.
# "Preferred" = adresse active (ni en cours de verification, ni en doublon).
function Get-GoodIp($name) {
    @(Get-NetIPAddress -InterfaceAlias $name -AddressFamily IPv4 -ErrorAction SilentlyContinue |
        Where-Object { $_.IPAddress -notlike '169.254.*' -and "$($_.AddressState)" -eq 'Preferred' })
}
# Redemarre la carte pour effacer un etat DHCP bloque (conflit d'adresse), puis attend l'IP.
# Si elle ne vient pas, demande un renouvellement ; deux essais en tout.
function Reset-Dhcp($name) {
    $t0 = Get-Date
    # Anti-boucle : au plus 6 redemarrages en 30 minutes (une panne du reseau ne se repare pas ici)
    # Les heures des redemarrages sont gardees dans le registre (separees par ;) car chaque
    # redemarrage peut declencher un nouveau lancement du script, qui ne se souvient de rien
    $recent = @("$((Get-ItemProperty $regKey -ErrorAction SilentlyContinue).Redemarrages)" -split ';' |
        Where-Object { $_ } | ForEach-Object { [datetime]::ParseExact($_, 'yyyy-MM-dd HH:mm:ss', $null) } |
        Where-Object { $_ -gt $t0.AddMinutes(-30) })
    if ($recent.Count -ge 6) {
        Write-Journal "ATTENTION : deja $($recent.Count) redemarrages de $name en 30 min : pause pour eviter une boucle (probleme reseau ?)" -Important
        return
    }
    if (-not (Test-Path $regKey)) { New-Item $regKey -Force | Out-Null }
    Set-ItemProperty $regKey -Name Redemarrages -Value ((@($recent | ForEach-Object { $_.ToString('yyyy-MM-dd HH:mm:ss') }) + $t0.ToString('yyyy-MM-dd HH:mm:ss')) -join ';')
    for ($essai = 1; $essai -le 2; $essai++) {
        if (-not (Test-Path $regKey)) { New-Item $regKey -Force | Out-Null }
        # Note de securite, au cas ou le PC s'arrete pendant que la carte est eteinte
        Set-ItemProperty $regKey -Name ReactiverStation -Value $name
        # finally : la carte est rallumee meme si une erreur survient au milieu
        try {
            Disable-NetAdapter -Name $name -Confirm:$false
            Start-Sleep -Seconds 2
        } finally {
            Enable-NetAdapter -Name $name -Confirm:$false
            Remove-ItemProperty $regKey -Name ReactiverStation
        }
        [void](Wait-Until 20 { "$((Get-NetAdapter -Name $name).Status)" -eq 'Up' })
        if (Wait-Until 20 { @(Get-GoodIp $name).Count -gt 0 }) { break }
        try { ipconfig.exe /renew $name | Out-Null } catch { }   # Un echec ici n'est pas grave : on verifie l'IP juste apres
        if (Wait-Until 10 { @(Get-GoodIp $name).Count -gt 0 }) { break }
        Write-Journal "Essai $essai : toujours pas d'IP sur $name"
    }
    $ip = @(Get-GoodIp $name)
    Write-Journal ("Redemarrage de $name : {0} apres {1:N0} s" -f $(if ($ip.Count) { "IP $($ip[0].IPAddress)" } else { 'pas d''IP' }), ((Get-Date) - $t0).TotalSeconds)
}
# Meme MAC = meme adresse IP. Windows refuse cette IP a la carte branchee tant que
# l'autre carte, sans cable, la garde. On eteint donc l'autre carte un court instant.
#   $active : nom de la carte qui doit avoir l'IP (celle qui a le cable)
#   $idle   : les autres cartes, susceptibles de garder l'IP
function Repair-Ip($active, $idle) {
    if (-not (Wait-Until 20 { "$((Get-NetAdapter -Name $active).Status)" -eq 'Up' })) {
        Write-Host "Pas de cable reseau sur $active : rien de plus a faire."
        Write-Journal "Pas de cable sur $active : fin"
        return
    }
    # L'IP arrive toute seule : on ne touche a rien
    if (Wait-Until 10 { @(Get-GoodIp $active).Count -gt 0 }) {
        Write-Host "Adresse IP de $active : $(@(Get-GoodIp $active)[0].IPAddress)"
        Write-Journal "OK : $active a l'IP $(@(Get-GoodIp $active)[0].IPAddress)"
        return
    }
    # Cartes suspectes : debranchees, non desactivees, mais ayant encore une adresse recue du DHCP
    $busy = @($idle | Where-Object {
        "$($_.Status)" -ne 'Up' -and "$($_.Status)" -ne 'Disabled' -and
        @(Get-NetIPAddress -InterfaceAlias $_.Name -AddressFamily IPv4 -ErrorAction SilentlyContinue |
            Where-Object { "$($_.PrefixOrigin)" -eq 'Dhcp' }).Count })
    if ($busy.Count -eq 0) {
        # Personne ne garde l'IP : on redemarre quand meme la carte une fois (etat DHCP bloque apres une veille)
        if (-not $PSCmdlet.ShouldProcess($active, "Redemarrer la carte pour redemander une adresse IP")) { return }
        Write-Journal "$active sans IP, aucune autre carte ne la garde : redemarrage de $active" -Important
        Reset-Dhcp $active
        if (@(Get-GoodIp $active).Count -eq 0) {
            Write-Warning "$active n'a pas d'adresse IPv4, mais l'autre carte n'en est pas la cause."
            Write-Journal "ATTENTION : $active n'a pas d'IP, et l'autre carte n'en est pas la cause (prise du switch ? reseau ?)" -Important
            return
        }
    }
    foreach ($card in $busy) {
        if (-not $PSCmdlet.ShouldProcess($card.Name, "Eteindre puis rallumer pour liberer l'adresse IP")) { continue }
        echo "[..] $($card.Name) garde l'adresse IP : extinction temporaire"
        Write-Journal "$($card.Name) garde l'IP : liberation, puis eteinte le temps que $active obtienne l'IP" -Important
        # Note gardee pour rallumer la carte au prochain lancement si le PC s'arrete ici
        if (-not (Test-Path $regKey)) { New-Item $regKey -Force | Out-Null }
        Set-ItemProperty $regKey -Name Reactiver -Value $card.Name
        # finally : l'autre carte est rallumee meme si la reparation echoue
        try {
            try { ipconfig.exe /release $card.Name | Out-Null } catch { }   # Facultatif : la carte est desactivee juste apres
            Disable-NetAdapter -Name $card.Name -Confirm:$false
            # Apres un conflit (veille, cable deplace), la carte reste bloquee : on la redemarre
            Reset-Dhcp $active
        } finally {
            Enable-NetAdapter -Name $card.Name -Confirm:$false
            Remove-ItemProperty $regKey -Name Reactiver
            echo "[OK] $($card.Name) rallumee"
        }
    }
    # En simulation rien n'a ete modifie : inutile de verifier le resultat
    if ($WhatIfPreference) { return }
    if (@(Get-GoodIp $active).Count -eq 0) { throw "Echec : $active n'a toujours pas d'adresse IPv4." }
    Write-Host -ForegroundColor Green "OK : adresse IP de $active : $(@(Get-GoodIp $active)[0].IPAddress)"
    Write-Journal "OK : $active a l'IP $(@(Get-GoodIp $active)[0].IPAddress)"
}
# Lance la reparation ; si la carte a un cable mais toujours pas d'IP, reessaie 1 minute
# plus tard, 3 essais en tout. Les cartes sont relues a chaque essai.
function Invoke-Repair($active, $idle) {
    $idleNames = @($idle | ForEach-Object Name)
    for ($essai = 1; $essai -le 3; $essai++) {
        $idleNow = @($idleNames | ForEach-Object { Get-NetAdapter -Name $_ -ErrorAction SilentlyContinue })
        $erreur = $null
        # L'erreur est mise de cote pour pouvoir reessayer ; elle est relancee a la fin
        try { Repair-Ip $active $idleNow } catch { $erreur = $_ }
        if ($WhatIfPreference) { return }
        $card = Get-NetAdapter -Name $active -ErrorAction SilentlyContinue
        # Inutile de reessayer : carte disparue, cable retire, ou IP obtenue
        if (-not $card -or "$($card.Status)" -ne 'Up' -or @(Get-GoodIp $active).Count) {
            if ($erreur) { throw $erreur }
            return
        }
        if ($essai -lt 3) {
            Write-Journal "Essai $essai sans IP sur $active : nouvel essai dans 1 minute" -Important
            Start-Sleep -Seconds 60
        } elseif ($erreur) {
            throw $erreur
        }
    }
}

# ---------------------------------------------------------------------------
# Verification des cables
# "Up" = cable branche et lien actif.
# ---------------------------------------------------------------------------
echo '[..] Verification des cables reseau'
$up = @($internal | Where-Object Status -eq 'Up')
if ($up.Count) {
    # Deux cartes actives avec la meme MAC perturberaient le reseau
    if ($dock.Status -eq 'Up') {
        throw 'Le port Ethernet du PC est aussi connecte : arret pour eviter un doublon de MAC.'
    }
    Title 'RESULTAT'
    Write-Host 'Cable branche sur le PC, pas sur la station : MAC de la station inchangee.'
    Write-Journal "Cable sur la prise du PC ($($up[0].Name)) : station non modifiee"
    # Cas inverse : le cable est revenu sur le PC et c'est la station qui peut garder l'IP
    if ($dock.MacAddress -eq $up[0].MacAddress) { Invoke-Repair $up[0].Name @($dock) }
    return
}
# Sans -Mac, on prend l'adresse d'usine du port integre (il en faut exactement un)
if (-not $Mac) {
    echo '[..] Lecture de la MAC du PC'
    if ($internal.Count -ne 1) { throw "Cartes Ethernet internes trouvees : $($internal.Count). Utilisez -Mac." }
    $Mac = ("$($internal[0].PermanentAddress)" -replace '[^0-9A-Fa-f]', '').ToUpper()
    if ($Mac -notmatch '^[0-9A-F]{12}$' -or $Mac -eq '000000000000') { throw 'MAC interne illisible. Utilisez -Mac.' }
}

# ---------------------------------------------------------------------------
# Changement de la MAC de la station
# ---------------------------------------------------------------------------
echo '[..] Comparaison des deux MAC'
Line 'MAC de la station' $dock.MacAddress
Line 'MAC voulue' $Mac
Title 'RESULTAT'
# Windows affiche la MAC avec des tirets : on les retire pour comparer.
# Meme si la MAC est deja bonne, l'IP peut etre bloquee : on lance quand meme la reparation.
if (($dock.MacAddress -replace '-', '') -eq $Mac) {
    Write-Host "Deja correct : $Mac"
    Write-Journal "Adresse deja correcte : $Mac"
    Invoke-Repair $dock.Name $internal
    return
}

if ($PSCmdlet.ShouldProcess($dock.InterfaceDescription, "MAC $($dock.MacAddress) -> $Mac")) {
    $oldMac = "$($dock.MacAddress)"
    Write-Host "  Changement en cours : $oldMac -> $Mac"
    # Set-NetAdapter refuse une MAC deja utilisee par une autre carte du PC : on passe par le pilote
    Set-NetAdapterAdvancedProperty -Name $dock.Name -RegistryKeyword NetworkAddress -RegistryValue $Mac -Confirm:$false
    echo '[..] Redemarrage de la carte et verification de la nouvelle MAC'
    # La carte redemarre pour appliquer le reglage : on attend, puis on controle qu'il a bien ete pris
    [void](Wait-Until 15 { ((Get-NetAdapter -Name $dock.Name).MacAddress -replace '-', '') -eq $Mac })
    $now = (Get-NetAdapter -Name $dock.Name).MacAddress -replace '-', ''
    if ($now -ne $Mac) { throw "Echec : la carte affiche $now au lieu de $Mac." }
    Write-Host -ForegroundColor Green "OK : $($dock.InterfaceDescription) utilise $Mac"
    Write-Journal "Adresse changee : $oldMac -> $Mac" -Important
    Invoke-Repair $dock.Name $internal
    Try-Info { Show-Adapter (Get-NetAdapter -Name $dock.Name) }
}
