# Sync-DockMac

![Windows 11](https://img.shields.io/badge/Windows-11-0078D6)
![PowerShell 5.1](https://img.shields.io/badge/PowerShell-5.1-5391FE)
![Statut](https://img.shields.io/badge/statut-en%20test-orange)

**Le PC garde la même adresse MAC, qu'il soit branché au réseau par sa propre prise ou par une station d'accueil.**

Script PowerShell pour Windows : il donne à la carte réseau d'une station d'accueil (ou d'un adaptateur USB) l'adresse MAC de la prise Ethernet intégrée du PC, quand le BIOS ne sait pas le faire (par exemple un PC Dell sur une station HP).

> [!IMPORTANT]
> Ce script change une adresse MAC. Demandez l'accord du responsable du réseau avant de l'utiliser.

## Sommaire

- [Le problème](#le-problème)
- [Installation](#installation)
- [Options](#options)
- [Comment ça marche](#comment-ça-marche)
- [Le cas de la veille](#le-cas-de-la-veille)
- [Journal et dépannage](#journal-et-dépannage)
- [Matériel](#matériel)
- [Sécurité](#sécurité)
- [Limites](#limites)
- [État des tests](#état-des-tests)

## Le problème

Certains réseaux reconnaissent les ordinateurs à leur adresse MAC. Une station d'accueil possède sa propre carte réseau, donc sa propre adresse : le réseau ne reconnaît plus le PC.

La fonction du BIOS qui règle cela (*MAC pass-through*) ne marche en général qu'avec une station **de la même marque** que le PC.

```mermaid
flowchart TB
    subgraph AVANT["Sans le script"]
        direction TB
        P1["PC portable<br/>adresse AA"] -->|USB-C| S1["Station d'une autre marque<br/>adresse BB"]
        S1 -->|câble réseau| R1["Le réseau voit BB<br/>PC non reconnu"]
    end
    subgraph APRES["Avec le script"]
        direction TB
        P2["PC portable<br/>adresse AA"] -->|USB-C| S2["La même station<br/>prend l'adresse AA"]
        S2 -->|câble réseau| R2["Le réseau voit AA<br/>PC reconnu"]
    end
    AVANT ~~~ APRES

    classDef ko fill:#fde2e1,stroke:#c0392b,color:#000
    classDef ok fill:#dff5e1,stroke:#1e8449,color:#000
    classDef neutre fill:#e8f0fe,stroke:#3b6fd4,color:#000
    class P1,P2,S1 neutre
    class R1 ko
    class S2,R2 ok
```

## Installation

### 1. Récupérer les fichiers

Sur la page GitHub : **Code** puis **Download ZIP**. Avant d'extraire : clic droit sur le ZIP, **Propriétés**, cocher **Débloquer**, **OK**.

| Fichier | Rôle |
|---|---|
| `Sync-DockMac.ps1` | Le script |
| `1-Lancer-une-fois.cmd` | Applique l'adresse une seule fois |
| `2-Installer-automatique.cmd` | Installe la tâche automatique sur le poste |

Gardez les trois fichiers **dans le même dossier**.

### 2. Brancher

Station branchée au PC, câble réseau **sur la station seulement**.

### 3. Lancer

```mermaid
flowchart TB
    A["Brancher la station<br/>câble réseau sur la station"] --> B["Double-clic sur<br/>1-Lancer-une-fois.cmd"]
    B --> C["Saisir un compte administrateur"]
    C --> D{"Message OK<br/>en vert ?"}
    D -->|oui| E["Double-clic sur<br/>2-Installer-automatique.cmd"]
    D -->|non| F["Voir Journal et dépannage"]
    E --> G["Terminé : plus aucun droit<br/>administrateur nécessaire"]

    classDef ok fill:#dff5e1,stroke:#1e8449,color:#000
    classDef ko fill:#fde2e1,stroke:#c0392b,color:#000
    classDef etape fill:#e8f0fe,stroke:#3b6fd4,color:#000
    class A,B,C,E etape
    class G ok
    class F ko
```

L'installation copie le script dans `C:\Program Files\Sync-DockMac` et crée la tâche planifiée `Sync-DockMac`. La clé USB ou le dossier téléchargé peut ensuite être retiré.

## Options

Dans un PowerShell **administrateur**, depuis le dossier du script :

```powershell
powershell -ExecutionPolicy Bypass -File .\Sync-DockMac.ps1 -Info
```

Remplacez `-Info` par l'option voulue. Sans option, le script applique l'adresse une fois.

| Option | Effet | Modifie le PC ? |
|---|---|---|
| `-Info` | Affiche le PC, la tâche et les cartes réseau | Non |
| `-WhatIf` | Montre ce que le script ferait | Non |
| *(aucune)* | Applique l'adresse une fois | Oui |
| `-Install` | Ajoute la tâche automatique | Oui |
| `-Uninstall` | Supprime la tâche automatique | Oui |
| `-Restore` | Remet **tous les réglages avancés** de la carte de la station à leur valeur d'origine | Oui |
| `-Adapter "Ethernet 2"` | Désigne la carte à utiliser (nom donné par `Get-NetAdapter`) | |
| `-Mac AABBCCDDEEFF` | Impose une adresse, pour un PC sans prise réseau (une adresse unique par PC) | |

`-Adapter` et `-Mac` peuvent être ajoutés à `-Install` : la tâche les réutilisera.

> [!TIP]
> Pour revenir en arrière complètement : d'abord `-Uninstall`, puis `-Restore`. Dans l'autre ordre, la tâche remettrait l'adresse du PC. Vérifiez ensuite avec `-Info` que la carte de la station a bien retrouvé son adresse d'usine.

## Comment ça marche

### Quand le script se lance

```mermaid
flowchart TB
    E1["Démarrage du PC"] --> T
    E2["Ouverture de session"] --> T
    E3["Connexion à un réseau"] --> T
    E4["Sortie de veille"] --> T
    E5["Conflit d'adresse IP"] --> T
    T["Tâche planifiée Sync-DockMac<br/>compte SYSTEM"] --> S["Le script vérifie<br/>et corrige si besoin"]
    S --> J["Journal<br/>seulement s'il a agi ou échoué"]

    classDef evt fill:#fff3cd,stroke:#b7950b,color:#000
    classDef tache fill:#e8f0fe,stroke:#3b6fd4,color:#000
    class E1,E2,E3,E4,E5 evt
    class T,S,J tache
```

La tâche tourne avec le compte SYSTEM : l'utilisateur n'a rien à faire et n'a pas besoin d'être administrateur. Elle fonctionne aussi sur batterie.

### Les décisions du script

```mermaid
flowchart TB
    A(["Lancement"]) --> B{"Une carte de<br/>station détectée ?"}
    B -->|aucune| Z1["Rien à faire"]
    B -->|plusieurs| Z2["Arrêt<br/>préciser<br/>-Adapter"]
    B -->|une seule| C{"Câble branché<br/>sur le PC ?"}

    C -->|oui| D{"Câble aussi<br/>sur la station ?"}
    D -->|oui| Z3["Arrêt : éviter deux<br/>adresses identiques"]
    D -->|non| E["La station n'est pas modifiée<br/>IP réparée sur le PC si besoin"]

    C -->|non| F["Lire l'adresse d'usine<br/>de la prise du PC"]
    F --> G{"La station a-t-elle<br/>déjà cette adresse ?"}
    G -->|non| H["Écrire l'adresse<br/>dans le pilote et vérifier"]
    G -->|oui| I
    H --> I["Vérifier l'adresse IP<br/>et réparer si besoin"]

    classDef stop fill:#fde2e1,stroke:#c0392b,color:#000
    classDef ok fill:#dff5e1,stroke:#1e8449,color:#000
    classDef action fill:#e8f0fe,stroke:#3b6fd4,color:#000
    class Z2,Z3 stop
    class Z1,E,I ok
    class F,H action
```

Le script passe par la propriété `NetworkAddress` du pilote : la commande `Set-NetAdapter -MacAddress` refuse une adresse déjà utilisée par une autre carte du même PC.

## Le cas de la veille

Comme les deux cartes ont la même adresse MAC, le réseau leur attribue la **même adresse IP**. Si le câble est déplacé du PC vers la station pendant la veille, la prise du PC garde encore cette IP : Windows la refuse à la station, qui se retrouve avec une adresse `169.254.x.x` (APIPA, pas d'accès).

```mermaid
sequenceDiagram
    autonumber
    participant U as Utilisateur
    participant P as Prise du PC
    participant S as Station
    participant W as Windows
    participant X as Sync-DockMac

    P->>W: connectée, IP 192.0.2.25
    U->>W: met le PC en veille
    U->>S: déplace le câble sur la station
    U->>W: réveille le PC
    S->>W: demande une IP
    W-->>S: refus, IP encore détenue par la prise du PC
    Note over S: 169.254.x.x, pas de réseau
    W->>X: événement (réveil ou conflit d'IP)
    X->>P: libère l'IP puis éteint la carte
    X->>S: redémarre la carte
    S->>W: redemande une IP
    W-->>S: IP 192.0.2.25 accordée
    X->>P: rallume la carte
```

### La réparation en détail

```mermaid
flowchart TB
    A{"La carte branchée<br/>a une IP valide ?"} -->|oui| OK["Terminé"]
    A -->|non| B{"L'autre carte, sans câble,<br/>garde une IP ?"}
    B -->|oui| C["Libérer cette IP<br/>et éteindre l'autre carte"]
    C --> D["Redémarrer la carte branchée"]
    D --> E["Rallumer l'autre carte"]
    B -->|non| F["Redémarrer la carte branchée"]
    E --> G{"IP obtenue ?"}
    F --> G
    G -->|oui| OK
    G -->|non| H{"Moins de<br/>3 essais ?"}
    H -->|oui| I["Attendre 1 minute"]
    I --> A
    H -->|non| KO["Échec noté dans le journal"]

    classDef ok fill:#dff5e1,stroke:#1e8449,color:#000
    classDef ko fill:#fde2e1,stroke:#c0392b,color:#000
    classDef action fill:#e8f0fe,stroke:#3b6fd4,color:#000
    class OK ok
    class KO ko
    class C,D,E,F,I action
```

Deux protections :

- **Anti-boucle :** au plus 6 réparations en 30 minutes (chacune redémarre la carte une ou deux fois). Une panne du réseau ne se répare pas depuis le PC.
- **Reprise après coupure :** si le PC s'éteint pendant qu'une carte est désactivée, elle est rallumée au lancement suivant. Si la station n'est plus là, le script s'en souvient et la rallume à un lancement où elle est de nouveau branchée (au plus tard au prochain démarrage, à l'ouverture de session ou à la sortie de veille).

Le script attend volontairement à plusieurs étapes : laissez passer une à deux minutes avant de conclure à un échec.

## Journal et dépannage

Journal : `C:\ProgramData\Sync-DockMac\journal.txt`

Il n'écrit rien quand tout va bien. Au-delà de 256 Ko, il est renommé en `journal.ancien.txt` et un nouveau commence.

Exemple (valeurs fictives) :

```text
2026-01-15 08:02:11 | --- Lancement (compte POSTE01$)
2026-01-15 08:02:14 | Station : Ethernet 2 - Realtek USB GbE Family Controller - Up - MAC A0-B1-C2-D3-E4-F5
2026-01-15 08:02:16 | Adresse changee : A0-B1-C2-D3-E4-F5 -> AABBCCDDEEFF
2026-01-15 08:02:28 | OK : Ethernet 2 a l'IP 192.0.2.25
```

| Message | Cause probable | Que faire |
|---|---|---|
| `Aucune carte de station detectee` | Station non reconnue, pilote absent ou carte désactivée | Lancer `-Info`, réactiver la carte, installer le pilote, ou utiliser `-Adapter` |
| `Plusieurs cartes possibles` | Station et adaptateur USB branchés ensemble | En retirer un, ou utiliser `-Adapter` |
| `Le port Ethernet du PC est aussi connecte` | Deux câbles réseau | Garder un seul câble |
| `Cartes Ethernet internes trouvees : 0` | PC sans prise réseau | Utiliser `-Mac` |
| `Echec : la carte affiche ... au lieu de ...` | Le pilote refuse le changement | Mettre le pilote à jour, ou changer d'adaptateur |
| `Pas de cable reseau sur ...` | Câble absent ou mal enfoncé | Vérifier le câble |
| `ATTENTION : ... l'autre carte n'en est pas la cause` | Prise murale, switch ou serveur DHCP | Tester une autre prise, prévenir le réseau |
| `ATTENTION : deja ... redemarrages` | Anti-boucle déclenché | Chercher une panne réseau |

> [!CAUTION]
> La sortie de `-Info` contient le nom du PC, son numéro de série et ses adresses. Ne la collez pas telle quelle dans une page publique.

## Matériel

La station est reconnue par l'identifiant USB du fabricant de sa puce réseau :

| Fabricant | Identifiant |
|---|---|
| Dell | `413C` |
| HP | `03F0` |
| Lenovo | `17EF` |
| Realtek | `0BDA` |
| ASIX | `0B95` |
| DisplayLink | `17E9` |
| Microsoft | `045E` |
| Apple (adaptateur branché sur un PC Windows) | `05AC` |
| D-Link | `2001` |

**Reconnu ne veut pas dire testé** : voir [État des tests](#état-des-tests). Une carte d'une autre marque peut être désignée avec `-Adapter`.

## Sécurité

- Le script copie l'adresse **du PC lui-même** (ou celle donnée avec `-Mac`). Techniquement, c'est du clonage d'adresse MAC.
- Une adresse MAC n'est pas une preuve d'identité. Pour un vrai contrôle d'accès, la solution est l'authentification 802.1X avec certificats.
- Aucun mot de passe n'est enregistré. Les fichiers `.cmd` ouvrent la fenêtre d'élévation de Windows.
- La tâche exécute en SYSTEM la copie placée dans `Program Files`, que seuls les administrateurs peuvent modifier.
- Lancez les fichiers `.cmd` depuis un dossier de confiance : ils exécutent en administrateur le script situé à côté d'eux.

## Limites

- Windows uniquement. Pas de version Mac.
- Un seul câble réseau : sur le PC **ou** sur la station, jamais les deux.
- Une seule station ou un seul adaptateur à la fois (sauf avec `-Adapter`).
- La carte de la station doit avoir un pilote fonctionnel.
- Le réseau n'est pas disponible avant le démarrage de Windows (démarrage PXE non concerné).
- `-Uninstall` supprime la tâche, mais laisse le dossier dans `Program Files` et le journal.

## État des tests

| Élément | Résultat |
|---|---|
| Dell Latitude 5420 + station HP G5 | Testé sur du vrai matériel (version antérieure) |
| Dell Latitude 5420 + station HP G6 | Testé sur du vrai matériel (version antérieure) |
| Adaptateurs USB Realtek | Testé sur du vrai matériel (version antérieure) |
| Relance automatique au redémarrage | Testé sur du vrai matériel (version antérieure) |
| Correction « câble déplacé pendant la veille » | **Simulation seulement** |
| Version actuelle du script | **Simulation seulement** (28 cas) |
| Adaptateur D-Link DUB-1312 | Pas de pilote sur le poste d'essai |
| PC HP | Non testé |
| Réseau à travers une station Dell | Non testé |

Avant un déploiement : essayer la version actuelle sur un poste, avec le cas de la veille (câble sur le PC, veille, câble sur la station, réveil).
