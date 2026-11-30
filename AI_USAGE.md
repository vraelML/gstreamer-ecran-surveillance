# Utilisation des outils d'IA

## Perimetre reel d'utilisation

Toute la partie technique du projet — les pipelines GStreamer, l'application C `src/monitor_sender.c`, le `CMakeLists.txt`, les scripts Linux dans `scripts/`, le debogage et les mesures de l'experience — a ete realisee sans outil d'IA.

Un outil d'IA a ete utilise uniquement sur trois points precis :

1. **Scripts de lancement Docker en local (Windows)** : aide a l'ecriture de `lancer-surveillance.ps1` et `lancer-surveillance.cmd` pour demarrer le conteneur `.devcontainer` directement sur mon propre Docker Desktop en local sans passer par GitHub Codespaces a chaque test.
2. **Mise en page des fichiers Markdown (`.md`)** : tous les fichiers `.md` (`README.md`, `architecture.md`, `debug-report.md`, `experiment.md`, `CONTRIBUTIONS.md`, `AI_USAGE.md`) ont d'abord ete rediges rapidement a la main (contenu technique, chiffres, commandes et explications), puis remis au propre et mis en page (structure des titres, tableaux, blocs de code, mise en forme) avec l'aide de l'IA.
3. **Role d'assistant pour verifier la syntaxe et poser des questions** : verification ponctuelle de syntaxes (options C/GLib, syntaxe Bash, ..) et questions de comprehension en cas de doute.

## 1. Outil utilise

- ChatGPT Codex

## 2. Membre ayant utilise l'outil

- Lilian Macrez.

## 3. Objectifs d'utilisation

- Ecrire un lanceur PowerShell (et son raccourci `.cmd`) capable de verifier Docker Desktop en mode Linux, construire l'image depuis `.devcontainer/`, ouvrir le bureau virtuel noVNC dans le navigateur local et lancer la demo ou `./scripts/verify.sh`.
- Mettre en forme proprement mes brouillons Markdown ecrits rapidement a la main (tableaux de mesures, listes de commandes, structure des sections) sans modifier le fond technique ni les resultats obtenus.
- Poser des questions rapides et verifier des points de syntaxe (GLib, GStreamer, Bash) comme avec un assistant de relecture.

## 4. Exemples de prompts utilises

> « j ai un projet gstreamer avec un dossier devcontainer qui installe desktop-lite et expose le port 6080 fait script powerShell qui build limage sur mon Docker Desktop local, monte le dossier courant dans /projet et ouvre noVNC dans le navigateur »

> « Voila mes notes en vrac pour architecture.md, debug-report.md et experiment.md avec mes mesures et mes commandes. met en page proprement en Markdown (titres, tableaux, blocs de code) sans inventer de chiffres ni changer ce que j ai fait »

> « verifie si ma syntaxe est bonne pour capter SIGINT proprement et envoyer un event oes sur le pip gstreamer

## 5. Suggestions retenues

- Reutiliser directement `.devcontainer/` avec `@devcontainers/cli build` pour garder exactement le meme environnement Ubuntu 24.04 + GStreamer qu'en Codespaces.
- Publier le port `6080` sur un port ephemere local (`127.0.0.1::6080`), attendre que noVNC reponde avant d'ouvrir le navigateur, ajouter un bloc `try / finally` pour arreter le conteneur proprement et proposer le switch `-Verifier`.
- Organiser les rapports `.md` en sections numerotees, tableaux comparatifs (configuration `team.conf` et resultats de `measurements.csv`) et blocs de code lisibles.

## 6. Suggestions rejetees ou corrigees

- Pour Docker : j'ai rejete la creation d'un second `Dockerfile` separe pour le local afin de ne pas diverger de `.devcontainer/Dockerfile`, et j'ai remplace l'ouverture immediate de `localhost:6080` par une boucle d'attente `Invoke-WebRequest`.
- Pour les `.md` : j'ai supprime plusieurs reformulations trop generiques ou des phrases que l'IA ajoutait sur des elements non testes (par exemple des mentions de latence mesuree alors que je n'ai mesure que le CPU et la taille des fichiers).

## 7. Limite ou erreur technique constatee dans une reponse de l'IA

La premiere version du script PowerShell demarrait le conteneur avec `docker run ... sleep infinity` sans specifier `--entrypoint /usr/local/share/desktop-init.sh` ni `-e DISPLAY=:1`. Resultat : le serveur X virtuel et noVNC ne demarraient pas, le port 6080 restait ferme et `ximagesink` echouait a ouvrir un affichage. De plus, avec `$ErrorActionPreference = 'Stop'`, l'appel initial a `docker info` faisait planter le script quand Docker Desktop etait eteint ; il a fallu isoler cette verification dans une fonction avec `Continue`. Cote mise en page Markdown, une premiere passe avait aussi modifie le nom d'une colonne de `measurements.csv` dans un tableau, ce que j'ai corrige en verifiant contre le fichier reel.

## 8. Tests de validation

- Lancement de `lancer-surveillance.cmd` sous Windows avec Docker Desktop arrete puis demarre, verification de l'ouverture de noVNC et de l'affichage des fenetres emetteur/recepteur.
- Execution de `lancer-surveillance.cmd -Verifier` et verification du code retour `0` et de `OVERALL=PASS` dans `artifacts/verification-summary.txt`.
- Relecture complete de tous les `.md` en verifiant chaque commande, nom de fichier, nom d'element GStreamer et chiffre face au code reel et aux fichiers `evidence/measurements.csv` et `evidence/pipeline.png`.
- Execution de `./scripts/clean.sh && ./scripts/build.sh && ./scripts/verify.sh` dans le conteneur Linux.

## 9. Ce que j'en ai retenu

L'IA fait gagner du temps sur la mise en page Markdown et sur l'outillage d'automatisation autour de Docker/PowerShell, mais elle laisse facilement passer des details concrets (`desktop-init.sh`, `DISPLAY`, gestion d'erreurs PowerShell ou petites derives entre un texte mis en forme et les vrais fichiers). Une relecture attentive et des tests reels restent indispensables.
