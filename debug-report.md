# Rapport de debogage : echec du decodage H.264 lors d'une reception tardive

## 1. Symptome observe

Lorsque le recepteur (`./scripts/receiver.sh --test`) etait lance avant l'emetteur, les trois images de test etaient decodees presque immediatement et le script retournait `0`. En revanche, si l'emetteur tournait deja depuis 2 secondes avant le demarrage du recepteur, ce dernier restait bloque jusqu'au `timeout` de 4 secondes (code de sortie `124`) sans afficher d'image ni produire d'EOS.

## 2. Hypotheses initiales

Deux pistes principales ont ete formulees :

1. **Hypothese A (transport / negociation RTP)** : les paquets UDP n'arrivent pas sur le bon port ou les caps RTP cote recepteur empechent le flux d'entrer dans la chaine de decodage.
2. **Hypothese B (flux H.264 incomplet a l'arrivee)** : les paquets RTP arrivent bien, mais le recepteur demarre en cours de GOP et manque l'image cle (IDR) ainsi que les parametres SPS/PPS indispensables au decodeur `avdec_h264`.

## 3. Commandes utilisees pendant l'investigation

Verification des proprietes par defaut de l'encodeur et du payloader avec `gst-inspect-1.0` :

```bash
gst-inspect-1.0 x264enc | grep -A3 'key-int-max'
gst-inspect-1.0 rtph264pay | grep -A3 'config-interval'
```

Inspection des caps negociees cote recepteur avec `gst-launch-1.0 -v`, puis suivi des unites NAL recues par le depayloader avec `GST_DEBUG` :

```bash
timeout 4s gst-launch-1.0 -v udpsrc address=127.0.0.1 port=5123 \
  caps='application/x-rtp,media=video,clock-rate=90000,encoding-name=H264,payload=96' \
  ! rtpjitterbuffer latency=100 ! rtph264depay ! h264parse ! avdec_h264 ! fakesink num-buffers=3 sync=false

GST_DEBUG_NO_COLOR=1 GST_DEBUG=rtph264depay:5 timeout 4s ./scripts/receiver.sh --test
```

## 4. Extrait de trace pertinent

Extrait filtre (moins de 20 lignes) lors d'un demarrage tardif du recepteur avant puis apres correction :

```text
--- Avant correction (recepteur lance 2 s apres l'emetteur) ---
Setting pipeline to PLAYING ...
New clock: GstSystemClock
rtph264depay0: handle NAL type 9
rtph264depay0: handle NAL type 1
rtph264depay0: handle NAL type 9
rtph264depay0: handle NAL type 1
# Aucun decodage avant expiration du delai -> code de retour 124

--- Apres correction (key-int-max=15 et config-interval=-1) ---
Setting pipeline to PLAYING ...
New clock: GstSystemClock
Got EOS from element "pipeline0".
Execution ended after 0:00:01.312
# Code de retour 0 (3 images decodees)
```

## 5. Diagnostic alternatif envisage et rejete

L'**hypothese A** (mauvais port UDP ou caps RTP incompatibles bloquant la reception) a ete **rejetee**.

**Preuve de rejet** : dans la trace `GST_DEBUG=rtph264depay:5`, l'element `rtph264depay0` recoit et traite bien des unites NAL (type 9 : *Access Unit Delimiter*, type 1 : *non-IDR slice*). Cela prouve que `udpsrc` recoit les datagrammes sur `127.0.0.1:5123` et que les caps RTP sont bien acceptees par `rtpjitterbuffer` et `rtph264depay`.

## 6. Cause racine identifiee

Par defaut dans `x264enc`, la propriete `key-int-max=0` laisse x264 utiliser son intervalle automatique maximal (jusqu'a 250 images). A 10 images/s, cela represente jusqu'a 25 secondes entre deux images cles IDR. Un recepteur qui se connecte 2 secondes apres le demarrage rate l'IDR initial et les en-tetes SPS/PPS, puis ne recoit que des tranches inter-images (NAL type 1) impossibles a decoder seul dans une fenetre de 4 secondes.

## 7. Correction appliquee

Dans `src/monitor_sender.c`, la branche reseau H.264 a ete modifiee pour fixer :

- `key-int-max=15` sur `x264enc` ;
- `config-interval=-1` sur `rtph264pay`.

## 8. Pourquoi la correction fonctionne

Avec `key-int-max=15` a 10 fps, l'encodeur insere une image cle IDR au moins toutes les 1,5 secondes. De son cote, `config-interval=-1` demande a `rtph264pay` de renvoyer automatiquement les parametres SPS et PPS a chaque image IDR. Un recepteur qui rejoint le flux en cours de route dispose donc rapidement d'un point d'entree complet pour initialiser `avdec_h264` et decoder les images.

## 9. Procedure pour reproduire le defaut d'origine

1. Dans un premier terminal, lancer l'ancienne chaine sans `key-int-max` borne :

```bash
gst-launch-1.0 -q videotestsrc is-live=true num-buffers=80 \
  ! video/x-raw,format=I420,width=800,height=450,framerate=10/1 \
  ! x264enc tune=zerolatency speed-preset=ultrafast bitrate=600 \
  ! h264parse ! rtph264pay pt=96 config-interval=1 \
  ! udpsink host=127.0.0.1 port=5123 sync=false
```

2. Attendre environ 2 secondes, puis dans un second terminal lancer le recepteur avec un timeout de 4 secondes :

```bash
GST_DEBUG_NO_COLOR=1 GST_DEBUG=rtph264depay:5 timeout 4s ./scripts/receiver.sh --test
echo "Code retour : $?"
```

Le recepteur depasse le delai et retourne `124` alors que des NAL type 1 apparaissent dans la trace.

3. Laisser la premiere commande se terminer, puis refaire le test avec le binaire corrige (`./scripts/sender.sh --headless --duration 7` dans le terminal 1, puis le recepteur 2 secondes plus tard dans le terminal 2) : le recepteur recoit une image cle, decode 3 images et s'arrete proprement avec le code `0`.
