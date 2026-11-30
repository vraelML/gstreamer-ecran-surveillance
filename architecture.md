# Architecture du systeme de surveillance GStreamer

## Schema global de l'emetteur

Le pipeline de `monitor_sender` part d'une source commune qui genere la mire et ajoute les incrustations, puis un element `tee` duplique le flux brut vers trois branches independantes.

```mermaid
flowchart LR
    SRC["videotestsrc (is-live=true)"] --> CAPS["Caps brutes I420\n800x450 @ 10 fps"]
    CAPS --> BAL["videobalance\n(video_balance)"]
    BAL --> TXT["textoverlay\n(info_overlay)"]
    TXT --> CLK["timeoverlay\n(clock_overlay)"]
    CLK --> TEE["tee (splitter)"]

    TEE --> QA["queue (q_preview)\nleaky=downstream"]
    QA --> CONV["videoconvert"]
    CONV --> SINKA["ximagesink\n(ou fakesink en --headless)"]

    TEE --> QB["queue (q_record)"]
    QB --> ENC_B["x264enc\nbitrate=800"]
    ENC_B --> PARSE_B["h264parse"]
    PARSE_B --> MUX["matroskamux\n(ou mpegtsmux)"]
    MUX --> FILE["filesink (file_sink)"]

    TEE --> QC["queue (q_network)\nleaky=downstream"]
    QC --> ENC_C["x264enc + h264parse\n(ou jpegenc)"]
    ENC_C --> PAY["rtph264pay pt=96\n(ou rtpjpegpay pt=96)"]
    PAY --> UDP["udpsink\n127.0.0.1:5123"]
```

Un graphe reel genere directement par GStreamer (`GST_DEBUG_DUMP_DOT_DIR`) pendant l'execution de `monitor_sender` est disponible dans [evidence/pipeline.png](evidence/pipeline.png).

## Roles des principaux elements GStreamer

- `videotestsrc` : produit un flux video en direct (`is-live=true`) selon la mire configuree (`smpte`, `ball`, `snow` ou `zone-plate`).
- `capsfilter` (caps brutes avant `tee`) : impose le format pixel, la resolution et la cadence a la sortie de la source. Avec `config/team.conf`, les caps utilisees avant le `tee` sont :
  `video/x-raw,format=I420,width=800,height=450,framerate=10/1`.
- `videobalance` (`video_balance`) : ajuste la luminosite a la volee (alterne entre `0.00` et `0.20` toutes les 5 secondes sans reconstruire le pipeline).
- `textoverlay` (`info_overlay`) : incruste le nom du membre (`Lilian Macrez`), la resolution et la cadence a la position choisie (`top-center` par defaut).
- `timeoverlay` (`clock_overlay`) : incruste le temps ecoule en bas a gauche pour ne jamais chevaucher le bandeau de texte.
- `tee` (`splitter`) : duplique les tampons vers les trois branches (apercu, enregistrement, reseau).
- `videoconvert` : convertit le format I420 vers un format accepte par le sink d'affichage X11 (`ximagesink`).
- `x264enc` (et `jpegenc` si `NETWORK_CODEC=jpeg`) : compresse les images brutes en flux video encode.
- `h264parse` : analyse le flux H.264 pour exposer des caps propres (alignement des unites NAL, profil, parametres SPS/PPS) au muxer et au payloader.
- `matroskamux` / `mpegtsmux` : encapsule le flux H.264 dans un conteneur fichier (`.mkv` ou `.ts`) avec les metadonnees et l'index necessaires a la relecture.
- `filesink` (`file_sink`) : ecrit les octets produits par le muxer sur disque.
- `rtph264pay` / `rtpjpegpay` : decoupe le flux deja compresse en paquets RTP (`payload=96`, horloge `90000` Hz).
- `udpsink` : envoie les datagrammes RTP sur `127.0.0.1` vers le port configure (`5123` par defaut).

## Video brute vs video compressee

- **Parties en video brute (`video/x-raw`)** :
  - Toute la chaine commune de `videotestsrc` jusqu'au `tee` (en passant par `videobalance`, `textoverlay` et `timeoverlay`), au format I420.
  - Toute la branche A (apercu local) : `q_preview -> videoconvert -> ximagesink/fakesink`.
  - L'entree des branches B et C avant les encodeurs (`q_record` jusqu'a `x264enc`, et `q_network` jusqu'a `x264enc` ou `jpegenc`).
  - Cote recepteur, tout ce qui suit le decodeur (`avdec_h264` ou `jpegdec`) jusqu'a `ximagesink` ou `fakesink`.
- **Parties en video compressee (`video/x-h264`, `image/jpeg`, `application/x-rtp`)** :
  - Dans la branche B : a partir de la sortie de `x264enc`, puis `h264parse`, `matroskamux`/`mpegtsmux` et `filesink`.
  - Dans la branche C : a partir de la sortie de `x264enc` (ou `jpegenc`), puis `h264parse`, `rtph264pay` (ou `rtpjpegpay`) et `udpsink`.
  - Cote recepteur : de `udpsrc` jusqu'a l'entree du decodeur (`rtpjitterbuffer`, `rtph264depay`/`rtpjpegdepay`, `h264parse`).

## Encodeur, payloader, parser et muxer

- **Encodeur vs payloader RTP** : l'encodeur (`x264enc` ou `jpegenc`) reduit le debit en transformant des images brutes en flux compresse. Le payloader RTP (`rtph264pay` ou `rtpjpegpay`) ne compresse pas l'image : il decoupe le flux deja encode en paquets compatibles MTU et ajoute les en-tetes RTP (numero de sequence, timestamp, type de payload 96).
- **Role du parser (`h264parse`)** : il structure le flux H.264 entre la sortie de l'encodeur (ou du depayloader) et l'element suivant (muxer, payloader ou decodeur). Il gere notamment le format du flux (byte-stream vs AVC) et l'insertion des parametres SPS/PPS.
- **Role du muxer d'enregistrement (`matroskamux` / `mpegtsmux`)** : un flux H.264 brut ne contient pas les informations de conteneur (duree, horodatage conteneur, table d'index pour naviguer dans la video). Le muxer emballe le flux dans un vrai fichier `.mkv` ou `.ts` lisible par n'importe quel lecteur.

## Configuration d'enregistrement et de transmission

- **Enregistrement (branche B)** : codec H.264 (`x264enc`, `bitrate=800`, `tune=zerolatency`, `speed-preset=ultrafast`, `key-int-max=FPS`), parse par `h264parse`, puis muxage en Matroska (`.mkv`, reglage par defaut dans `team.conf`) ou MPEG-TS (`.ts`).
- **Transmission reseau (branche C)** : avec la configuration par defaut, codec H.264 (`x264enc`, `bitrate=600`, `key-int-max=15`), `h264parse`, payloader `rtph264pay` avec `pt=96` et `config-interval=-1`, emis en UDP vers `127.0.0.1:5123`. Si `NETWORK_CODEC=jpeg`, cette branche utilise `jpegenc ! rtpjpegpay pt=96` (l'enregistrement reste en H.264).

## Role de chaque `queue`

Sans `queue` apres un `tee`, les trois branches s'executent dans le meme thread et un ralentissement sur une sortie bloque toutes les autres.

- `q_preview` (branche A) : isole l'affichage X11 dans son propre thread. Elle est configuree en `leaky=downstream max-size-buffers=4` pour jeter les anciennes images si l'affichage prend du retard, sans freiner l'enregistrement ni le reseau.
- `q_record` (branche B) : isole l'encodage et l'ecriture disque dans un thread dedie. Elle n'est pas en mode `leaky` afin de ne perdre aucune image dans le fichier enregistre.
- `q_network` (branche C) : isole l'encodage reseau et l'envoi UDP. Configuree en `leaky=downstream max-size-buffers=10` pour privilegier la fraicheur du flux en direct plutot que d'accumuler du retard.

## Reconstruction du flux cote recepteur

Le script `scripts/receiver.sh` reconstruit le flux en plusieurs etapes :

1. `udpsrc` ecoute sur `127.0.0.1:5123`. Comme le systeme envoie du RTP brut sans negociation RTSP/SDP, `udpsrc` ne peut pas deviner le codec ni l'horloge des paquets : il faut donc lui fournir des **caps RTP explicites** (`application/x-rtp,media=video,clock-rate=90000,encoding-name=H264,payload=96`, ou `JPEG`).
2. `rtpjitterbuffer latency=100` reordonne les paquets UDP et absorbe les petites variations de delai.
3. Le **depayloader RTP** (`rtph264depay` ou `rtpjpegdepay`) est indispensable pour retirer les en-tetes RTP et reassembler les fragments en unites video completes comprehensibles par le decodeur.
4. En H.264, `h264parse ! avdec_h264` decode le flux en images brutes (en JPEG, `jpegdec` joue ce role).
5. Enfin, `videoconvert ! ximagesink` affiche la video en mode normal, ou `fakesink num-buffers=3` valide la reception en mode test.

## Finalisation propre de l'enregistrement

A la fin de la duree demandee (`--duration`) ou a la reception de `SIGINT`/`SIGTERM` (`Ctrl+C`), `monitor_sender` n'interrompt pas brutalement le processus : il injecte un evenement **EOS** (`gst_event_new_eos()`) dans le pipeline. L'EOS traverse `x264enc`, `h264parse` puis `matroskamux`/`mpegtsmux`, ce qui force le muxer a vider ses tampons et ecrire les en-tetes de fin du fichier. Le programme attend le message `GST_MESSAGE_EOS` sur le bus (avec une securite de 5 secondes) avant de passer le pipeline a `GST_STATE_NULL` et de liberer les ressources.

## Mode normal vs mode test / sans fenetre

- **Emetteur** : en mode normal, la branche A affiche le flux dans une fenetre X11 (`ximagesink`). Avec `--headless`, seul ce sink est remplace par `fakesink sync=false` ; les branches enregistrement et RTP restent strictement identiques et chaque changement dynamique de luminosite est trace sur la sortie standard.
- **Recepteur** : en mode `--display` (par defaut), les images decodees sont affichees via `videoconvert ! ximagesink`. En mode `--test`, la sortie utilise `fakesink num-buffers=3 sync=false` avec un `timeout` de 20 secondes : le recepteur ne passe a EOS (et ne rend le code 0) que si trois vraies images ont ete recues et decodees.

## Choix d'implementation en C (`gst_parse_launch` vs construction manuelle)

J'ai choisi **l'option B (`gst_parse_launch()`)** dans `src/monitor_sender.c`, en recuperant ensuite les elements nommes (`video_balance`, `info_overlay`, `file_sink`) avec `gst_bin_get_by_name()`.

- **Avantage** : la description du pipeline reste courte, lisible et tres proche des commandes `gst-launch-1.0` utilisees en TP, ce qui reduit le code repetitif de creation et de liaison des elements et facilite la maintenance.
- **Limite** : les fautes de frappe dans les noms d'elements, de proprietes ou de caps ne sont detectees qu'a l'execution (et non a la compilation), et on a moins de controle fin sur les pads dynamiques ou les liaisons conditionnelles qu'avec `gst_element_factory_make()` et `gst_element_link()`.

## Regenerer le graphe GStreamer

```bash
mkdir -p artifacts/dot
GST_DEBUG_DUMP_DOT_DIR="$PWD/artifacts/dot" ./scripts/sender.sh --headless --duration 6
dot -Tpng -Gdpi=85 artifacts/dot/monitor_sender.dot -o evidence/pipeline.png
```
