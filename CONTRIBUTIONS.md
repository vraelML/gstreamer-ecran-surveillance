# Contributions

## Membre de l'equipe

- **Lilian Macrez** (travail individuel)

## Repartition du travail

Comme je realise cet exercice seul, j'ai pris en charge l'ensemble du projet :

- **Architecture GStreamer et configuration** : mise en place de `config/team.conf`, conception du pipeline a trois branches avec `tee`, `queue`, incrustations texte/horloge, enregistrement H.264 et flux RTP/UDP (`architecture.md`, graphe `evidence/pipeline.png`).
- **Application native en C** : ecriture de `src/monitor_sender.c` et `CMakeLists.txt` (parsing des options en ligne de commande, gestion du bus GStreamer, changement dynamique de la luminosite sur `video_balance`, arret propre via EOS sur duree ou signal).
- **Scripts et verification automatisee** : ecriture des scripts dans `scripts/` (`clean.sh`, `build.sh`, `sender.sh`, `receiver.sh`, `play-recording.sh`, `run-experiment.sh`, `verify.sh`).
- **Debogage et experience** : diagnostic du probleme de reception H.264 tardive (`debug-report.md`) et campagne de mesure 5 fps contre 15 fps (`experiment.md`, `evidence/measurements.csv`).
- **Documentation** : redaction du `README.md` et des rapports techniques.

## Parties collaboratives

Aucune partie collaborative, l'exercice etant effectue en autonomie complete.

## Tests realises

- Execution repetee de la sequence `./scripts/clean.sh && ./scripts/build.sh && ./scripts/verify.sh` (deux passes d'affilee) dans le conteneur Linux.
- Tests manuels en mode graphique via le bureau virtuel (apercu local + recepteur reseau + lecture de l'enregistrement avec `play-recording.sh`).
- Reproduction du defaut de reception tardive et verification de la correction avec `GST_DEBUG=rtph264depay:5`.
- Execution complete de `./scripts/run-experiment.sh` (deux essais de 45 secondes) pour produire `evidence/measurements.csv`.

## Relecture et validation

L'ensemble des composants (code C, scripts Bash, configuration et documentation) a ete relu et verifie par Lilian Macrez par rapport a la grille d'auto-verification du sujet.
