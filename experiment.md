# Experience d'ingenierie : impact de la cadence (5 fps vs 15 fps)

## Question etudiee

Dans le cadre de notre systeme de surveillance video, quel est l'impact du passage de **5 images/s** a **15 images/s** sur la consommation CPU et sur la taille du fichier enregistre sur disque ?

## Hypothese

Multiplier la cadence par trois oblige le pipeline a generer, incruster et encoder trois fois plus d'images par seconde (dans la branche d'enregistrement comme dans la branche RTP). Je m'attends donc a une nette hausse du temps CPU (proche d'un facteur 2,5 a 3). En revanche, comme l'encodeur H.264 d'enregistrement conserve un debit cible fixe (`bitrate=800` kbit/s), la taille finale du fichier `.mkv` devrait tres peu varier.

## Configurations comparees

Une seule variable principale est modifiee entre les deux essais :

- **Configuration A** : `--fps 5` pendant 45 secondes ;
- **Configuration B** : `--fps 15` pendant 45 secondes.

## Variables controlees

Tous les autres parametres restent strictement identiques d'un essai a l'autre :

- mire `smpte`, resolution `800x450`, format brut `I420` ;
- mode `--headless` (apercu sur `fakesink`), changement de luminosite toutes les 5 s ;
- enregistrement H.264 (`x264enc tune=zerolatency speed-preset=ultrafast bitrate=800`) dans un conteneur Matroska (`.mkv`) ;
- branche reseau H.264/RTP active vers `127.0.0.1:5123` (sans recepteur lance pendant la mesure) ;
- execution dans le meme conteneur Linux Ubuntu 24.04 (GStreamer 1.24.2).

## Methode de mesure

La mesure est automatisee par `scripts/run-experiment.sh` :

```bash
./scripts/build.sh
./scripts/run-experiment.sh
```

Le script execute successivement les deux configurations pendant 45 secondes chacune, ecrit les videos dans `artifacts/experiment/`, mesure le temps reel ainsi que les temps CPU utilisateur et systeme via la commande interne `time` de Bash (`TIMEFORMAT='%3R %3U %3S'`), et releve la taille exacte du fichier finalise avec `stat -c '%s'`. Les donnees brutes sont conservees dans [evidence/measurements.csv](evidence/measurements.csv).

## Resultats

| Configuration | Duree cible | Duree reelle | CPU utilisateur | CPU systeme | CPU total | Taille du fichier |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 5 fps | 45 s | 45,781 s | 1,006 s | 0,706 s | 1,712 s | 4 334 259 octets (~4,13 Mio) |
| 15 fps | 45 s | 44,971 s | 2,965 s | 1,479 s | 4,444 s | 4 523 576 octets (~4,31 Mio) |

En passant de 5 a 15 fps :

- le **temps CPU total** passe de 1,712 s a 4,444 s, soit environ **2,6 fois plus de charge CPU** (environ 3,7 % contre 9,9 % d'un coeur en moyenne sur la periode) ;
- la **taille du fichier** passe de 4,33 Mo a 4,52 Mo, soit seulement **+4,4 %**, ce qui correspond dans les deux cas a un debit moyen proche des 800 kbit/s demandes a `x264enc` (environ 757 kbit/s a 5 fps contre 805 kbit/s a 15 fps).

## Limites de la mesure

- Chaque configuration a ete mesuree sur une seule execution de 45 secondes dans un conteneur partageant le CPU de la machine hote.
- La source est une mire synthetique (`smpte`) presque statique : sur une vraie camera avec du mouvement et du bruit de capteur, le comportement de l'encodeur et la qualite subjective varieraient davantage.
- La mesure `time` englobe le lanceur `./scripts/sender.sh` et la commande `timeout` (un surcout marginal mais present).
- Ni la qualite visuelle objective (PSNR/SSIM) ni la latence reseau bout en bout n'ont ete mesurees ici.

## Conclusion d'ingenierie

Les resultats confirment l'hypothese : dans notre pipeline a debit cible constant, augmenter la cadence de 5 a 15 fps n'alourdit presque pas le stockage (+4,4 %), mais multiplie par 2,6 la charge CPU.

Pour un systeme de surveillance video, le choix depend donc directement du compromis recherche :

- **Charge CPU et densite de cameras** : a 5 fps, la consommation CPU reste tres faible, ce qui permettrait de faire tourner plusieurs flux en parallele sur une petite machine.
- **Qualite d'image et fluidite** : a debit constant (`800 kbit/s`), 5 fps alloue trois fois plus de bits par image, ce qui donne des images individuelles tres propres mais des mouvements saccades. A 15 fps, les deplacements sont bien plus lisibles, au prix d'une compression plus forte par image sur une scene chargee.
- **Reprise sur erreur et latence** : dans notre reglage d'enregistrement (`key-int-max=FPS`), les deux configurations gardent une image cle par seconde ; sur la branche reseau (`key-int-max=15`), 15 fps ramene l'intervalle entre images cles a 1 seconde au lieu de 3 secondes a 5 fps, ce qui accelere la reprise apres perte de paquets ou arrivee tardive d'un recepteur.
- **Complexite et interoperabilite** : le changement de cadence ne rajoute aucune complexite d'architecture et reste pleinement compatible H.264/Matroska et RTP.

En pratique, **5 fps** convient pour de la surveillance statique econome en CPU, tandis que **10 a 15 fps** constitue un meilleur compromis des qu'il faut suivre des mouvements fluides tout en gardant un espace disque quasi identique.
