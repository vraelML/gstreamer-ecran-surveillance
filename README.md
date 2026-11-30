# Systeme de surveillance video GStreamer

Projet realise par **Lilian Macrez**. Le systeme genere une mire video en direct avec incrustations, l'affiche localement, l'enregistre dans un fichier et la diffuse en RTP/UDP vers un recepteur sur la machine locale.

## Quick verification

Depuis un terminal Linux (GitHub Codespaces ou le conteneur du projet), a la racine du depot :

```bash
git clone https://github.com/vraelML/gstreamer-ecran-surveillance.git
cd gstreamer-ecran-surveillance
./scripts/clean.sh
./scripts/build.sh
./scripts/verify.sh
```

Si le depot est deja ouvert dans Codespaces, il suffit de lancer directement les trois scripts (`clean.sh`, `build.sh`, `verify.sh`).

- **Temps de compilation attendu** : environ 2 a 5 secondes dans le conteneur preconfigure.
- **Temps de verification attendu** : environ 15 a 20 secondes (dont 12 secondes d'emission en mode headless).
- **Emplacement des artefacts generes** :
  - binaire compile dans `build/monitor_sender` ;
  - journaux (`build.log`, `sender.log`, `receiver.log`, `verification.log`), resume `verification-summary.txt` et enregistrement de test `test-recording.mkv` dans `artifacts/`.

A la fin de `./scripts/verify.sh`, le fichier `artifacts/verification-summary.txt` doit se terminer par `OVERALL=PASS`.

## Dependances requises

Le projet necessite sous Linux :

- Bash et les utilitaires GNU classiques (`timeout`, `stat`, `grep`) ;
- un compilateur C (GCC), `cmake` (>= 3.16) et `pkg-config` ;
- GStreamer 1.0 (`gstreamer1.0-tools`, `gstreamer1.0-plugins-base-apps`, `gstreamer1.0-x`, `gstreamer1.0-plugins-good`, `gstreamer1.0-plugins-bad`, `gstreamer1.0-plugins-ugly`, `gstreamer1.0-libav`, `libgstreamer1.0-dev`) ;
- `graphviz` (`dot`) si l'on souhaite regenerer le schema PNG depuis un fichier `.dot`.

La liste complete des paquets Ubuntu 24.04 figure dans [.devcontainer/Dockerfile](.devcontainer/Dockerfile).

## Configuration de l'equipe

Les reglages actifs sont definis dans [config/team.conf](config/team.conf) (valeurs d'exemple du sujet) :

| Parametre | Valeur |
| --- | --- |
| Membre | Lilian Macrez |
| Mire (`PATTERN`) | `smpte` |
| Resolution (`WIDTH` x `HEIGHT`) | `800x450` |
| Cadence (`FPS`) | `10` fps |
| Port RTP/UDP (`PORT`) | `5123` |
| Position de l'overlay (`OVERLAY_POSITION`) | `top-center` |
| Conteneur (`CONTAINER`) | `matroska` (`.mkv`) |
| Codec reseau (`NETWORK_CODEC`) | `h264` |
| Duree normale (`RUNTIME`) | `60` s |

## Utilisation en mode graphique et lecture

Deux methodes permettent de lancer le projet : directement dans le devcontainer fourni (Codespaces / VS Code), ou en local sur un poste Windows avec Docker Desktop.

### Methode 1 : avec le Devcontainer / GitHub Codespaces (methode du cours)

Le dossier `.devcontainer/` configure automatiquement Ubuntu 24.04, GStreamer et le bureau virtuel noVNC.

Dans GitHub Codespaces (ou VS Code avec l'extension Dev Containers), ouvrir le port **6080** depuis l'onglet **Ports** pour afficher le bureau virtuel (mot de passe par defaut : `vscode`).

1. **Lancer le recepteur reseau graphique** dans un premier terminal :

```bash
./scripts/receiver.sh
```

2. **Lancer l'emetteur avec apercu local** dans un second terminal :

```bash
./scripts/sender.sh
```

Deux fenetres s'ouvrent (l'apercu local et le flux recu par RTP/UDP). L'emetteur s'arrete automatiquement apres la duree configuree dans `config/team.conf` ou sur `Ctrl+C`, en envoyant EOS pour finaliser proprement `artifacts/enregistrement.mkv`. Le recepteur s'arrete avec `Ctrl+C`.

3. **Relire un enregistrement** :

```bash
./scripts/play-recording.sh artifacts/enregistrement.mkv
```

Un exemple deja enregistre peut aussi etre relu directement :

```bash
./scripts/play-recording.sh recordings/sample.mkv
```

Pour un essai sans interface graphique (par exemple sans bureau X11), utiliser le mode headless :

```bash
./scripts/sender.sh --headless --duration 12
```

### Methode 2 : en local sur Windows avec Docker Desktop

Pour heberger et lancer le devcontainer directement sur un PC Windows sans passer par GitHub Codespaces, deux scripts utilitaires sont fournis a la racine : `lancer-surveillance.cmd` et `lancer-surveillance.ps1`.

**Prerequis sur le PC Windows :**
- **Docker Desktop** (demarre en mode conteneurs Linux) ;
- **Node.js** (necessaire uniquement au premier lancement pour construire l'image `.devcontainer` via `npx @devcontainers/cli`).

Si Docker Desktop ou Node.js est absent, le script s'arrete avec un message d'erreur explicite dans la console indiquant quel outil installer.

- **Lancer la demo graphique complete** (construit l'image si besoin, ouvre le bureau virtuel noVNC dans le navigateur, compile et lance recepteur + emetteur) : double-cliquer sur `lancer-surveillance.cmd` ou lancer :

```powershell
.\lancer-surveillance.ps1
```

- **Lancer uniquement la verification automatisee (`./scripts/verify.sh`) dans Docker** :

```powershell
.\lancer-surveillance.ps1 -Verifier
```

## Propriete dynamique

Pendant l'execution du pipeline, `monitor_sender` modifie toutes les 5 secondes la propriete **`brightness`** de l'element nomme **`video_balance`** (`videobalance`), en alternant entre `0.00` et `0.20` sans reconstruire le pipeline. Chaque changement est affiche sur la sortie standard (et dans `artifacts/sender.log` en mode headless) sous la forme :

```text
DYNAMIC_PROPERTY element=video_balance property=brightness value=0.20
```

## Limites connues

- La diffusion RTP/UDP cible uniquement `127.0.0.1` en unicast (un seul recepteur local).
- L'affichage graphique repose sur X11 (`ximagesink`) et demande un serveur X actif (bureau virtuel noVNC ou poste Linux X11).
- La verification automatique controle la reception RTP, le decodage et la validite du fichier en boucle locale, sans mesurer la latence bout en bout ni la perte de paquets sur un vrai reseau.

## Documents complementaires

- [architecture.md](architecture.md) : schema du pipeline, roles des elements et graphe GStreamer ([evidence/pipeline.png](evidence/pipeline.png)).
- [debug-report.md](debug-report.md) : investigation du probleme de reception H.264 tardive.
- [experiment.md](experiment.md) : comparaison 5 fps vs 15 fps ([evidence/measurements.csv](evidence/measurements.csv)).
- [CONTRIBUTIONS.md](CONTRIBUTIONS.md) et [AI_USAGE.md](AI_USAGE.md).
