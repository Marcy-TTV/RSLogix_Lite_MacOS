# Lanceur communautaire pour RSLogix Micro sur macOS

Lanceur Swift ARM64 pour **RSLogix Micro Starter Lite 8.30.00**. Il ouvre l’éditeur Windows via Wine 11.21 depuis le Finder ou le Dock, sans machine virtuelle Windows.

> Projet indépendant, sans affiliation à Rockwell Automation. RSLogix et RSLogix Micro sont des marques de Rockwell Automation.

## Prérequis

- Un Mac Apple Silicon avec Rosetta 2.
- Python 3 et les outils de ligne de commande Xcode pour compiler le lanceur.
- [Wine Devel 11.21 pour macOS](https://github.com/Gcenx/macOS_Wine_builds/releases/tag/11.21) et un préfixe Wine dans lequel tu as installé une copie de RSLogix Micro Starter Lite obtenue auprès d’une source autorisée. Les conditions de licence de Rockwell s’appliquent à cette copie.

## Compiler

Depuis la racine du dépôt, indique le chemin vers ton exemplaire de `Rs500.exe`.

```bash
./build.sh "/chemin/vers/Rs500.exe" "./RSLogix Micro.app"
```

Le dépôt distribue le code source du lanceur. Le script extrait l’icône de ta copie de `Rs500.exe` et construit le bundle macOS localement. Vérifie les droits de redistribution avant de publier un bundle contenant l’icône ou des fichiers Rockwell.

## Premier lancement

1. Quitte l’éditeur RSLogix s’il est ouvert dans le préfixe source.
2. Ouvre `RSLogix Micro.app` dans le Finder et clique sur **Importer l’environnement…**.
3. Sélectionne un dossier qui contient le bundle `wine-engine/Wine Devel.app` et le préfixe `wine-tests/prefix`. Le lanceur copie cet environnement dans `~/Library/Application Support/RSLogix Micro/Environment` et y conserve les préférences.
4. Utilise **Ouvrir un projet .RSS…** pour accéder à tes dossiers macOS. Pour activer le double-clic depuis le Finder, utilise **Associer les fichiers .RSS…**. macOS peut aussi appliquer ce choix aux fichiers de flux RSS.

Les journaux sont accessibles depuis **Afficher les journaux**.

## Compatibilité

Testé sur un MacBook Air M1 avec macOS 26.6.2. L’édition Ladder hors ligne, la vérification d’un projet MicroLogix 1100, la sauvegarde et la réouverture d’un fichier `.RSS` ont fonctionné. La simulation avec Emulate 500 et la communication via RSLinx restent à valider.
