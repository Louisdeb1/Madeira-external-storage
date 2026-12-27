# Madeira + ouvrir un `.exe`

IPA de [Madeira 0.3.19](https://github.com/willfaust/Madeira/releases/tag/v0.3.19) avec un module en plus : un `.exe`, `.msi`, `.bat` ou `.cmd` touché dans **Fichiers** s'ouvre dans Madeira, qui dit ce que c'est (32/64 bits, .NET, console, pilote…) puis le lance dans un bureau Windows.

- Fichier hors de Madeira : il est copié dans `C:\Programmes\<nom>\`.
- Programme avec des DLL ou des données : copier **tout son dossier** dans `Madeira › wine › drive_c`, puis toucher le `.exe` à cet endroit.
- Chaque programme lancé reçoit sa propre fiche dans la bibliothèque au redémarrage suivant de Madeira. « Dernier .exe ouvert » relance le dernier.
- Chemins avec accents : renommer avec des lettres simples (limite des scripts de Windows).
- En cas de souci : `madeira-exe-journal.txt`, dans le dossier Madeira de Fichiers, dit ce que le module a fait.

Ce que ça ne change pas : il faut JIT, et tout ne marche pas. Pilotes, anti-triche au niveau du noyau et programmes 16 bits sont exclus.

## Fichiers

| | |
|---|---|
| `mx_core.c` | lecture des `.exe`, noms sûrs, script de lancement (C pur, testé aussi avec Wine) |
| `MadeiraExe.m` | le module iPad |
| `patch_app.py`, `sign_app.sh`, `entitlements.py` | ajout à l'IPA, avec les mêmes droits |
| `tests/simulator.sh` | essai sur simulateur d'iPad avec une application qui remplace Madeira |

Le module est testé dans une application de remplacement, car Madeira ne tourne que sur un appareil réel.

## Licence

GPL-3.0-or-later, comme Madeira. Madeira est l'œuvre de Will Faust, camhawk et des autres contributeurs ; cette version modifiée n'est pas la leur, ne pas leur signaler ses bugs. Source de l'application : [étiquette v0.3.19](https://github.com/willfaust/Madeira/tree/v0.3.19).
