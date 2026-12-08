# Sync-DockMac

**La station d'accueil prend l'adresse réseau (MAC) du PC. Le réseau reconnaît alors le PC.**

```mermaid
flowchart LR
    A["PC"] --> B["Station<br/>prend l'adresse du PC"] --> C["Réseau<br/>reconnaît le PC"]
```

> [!IMPORTANT]
> Demandez l'accord du responsable du réseau avant de l'utiliser.

## Installer

1. Téléchargez : bouton **Code**, puis **Download ZIP**.
2. Clic droit sur le ZIP, **Propriétés**, cochez **Débloquer**, puis extrayez.
3. Branchez la station, avec le câble réseau **sur la station**.
4. Double-cliquez sur **`2-Installer-automatique.cmd`**.
5. Entrez un compte administrateur.

Quand `Tache installee.` s'affiche, c'est fini. Le script travaille ensuite tout seul.

Pour seulement essayer, sans rien installer : `1-Lancer-une-fois.cmd`.

### Depuis PowerShell

Ouvrez PowerShell **en administrateur** (clic droit sur Démarrer, **Terminal (administrateur)**), allez dans le dossier extrait avec `cd`, puis lancez l'une de ces commandes :

Lancer une fois :

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Sync-DockMac.ps1
```

Installer la tâche automatique :

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Sync-DockMac.ps1 -Install
```

## Ça ne marche pas ?

- Un seul câble réseau : sur la station **ou** sur le PC, pas les deux.
- Attendez 2 minutes.
- Regardez le journal : `C:\ProgramData\Sync-DockMac\journal.txt`

## Bon à savoir

- Windows uniquement.
- La version actuelle n'a été testée **qu'en simulation** : essayez-la sur un poste avant de la déployer.

Pour les détails (schémas, options, dépannage, sécurité) : [documentation détaillée](DOCUMENTATION.md).
