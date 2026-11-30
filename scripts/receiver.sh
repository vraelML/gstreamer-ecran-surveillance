#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

MODE="--display"
if [[ $# -eq 1 ]]; then
    MODE="$1"
elif [[ $# -gt 1 ]]; then
    echo "Erreur : trop d'arguments. Usage : $0 [--display | --test]" >&2
    exit 1
fi

if [[ "$MODE" == "--help" || "$MODE" == "-h" ]]; then
    echo "Usage : $0 [--display | --test]"
    exit 0
fi

if [[ "$MODE" != "--display" && "$MODE" != "--test" ]]; then
    echo "Erreur : mode inconnu '$MODE' (utilise --display ou --test)." >&2
    exit 1
fi

CONF_FILE="${TEAM_CONFIG:-config/team.conf}"
if [[ ! -r "$CONF_FILE" ]]; then
    echo "Erreur : fichier de configuration introuvable ($CONF_FILE)." >&2
    exit 1
fi

# shellcheck disable=SC1090
source "$CONF_FILE"

if [[ -z "${PORT:-}" || -z "${NETWORK_CODEC:-}" ]]; then
    echo "Erreur : PORT ou NETWORK_CODEC manquant dans $CONF_FILE." >&2
    exit 1
fi

case "$NETWORK_CODEC" in
    h264)
        ENCODING_NAME="H264"
        DECODE_STEPS=(rtph264depay '!' h264parse '!' avdec_h264)
        ;;
    jpeg)
        ENCODING_NAME="JPEG"
        DECODE_STEPS=(rtpjpegdepay '!' jpegdec)
        ;;
    *)
        echo "Erreur : codec reseau non supporte '$NETWORK_CODEC'." >&2
        exit 1
        ;;
esac

# Caps RTP explicites car aucun fichier SDP n'est echange entre emetteur et recepteur
RTP_CAPS="application/x-rtp,media=video,clock-rate=90000,encoding-name=${ENCODING_NAME},payload=96"

echo "Recepteur ${ENCODING_NAME} en attente sur 127.0.0.1:${PORT} (mode ${MODE})..."

if [[ "$MODE" == "--test" ]]; then
    # En mode test, on valide que 3 images sont bien decodees avant de quitter sur EOS
    export LC_ALL=C
    exec timeout --kill-after=2s 20s gst-launch-1.0 -m \
        udpsrc address=127.0.0.1 port="$PORT" caps="$RTP_CAPS" \
        '!' rtpjitterbuffer latency=100 \
        '!' "${DECODE_STEPS[@]}" \
        '!' fakesink num-buffers=3 sync=false
fi

exec gst-launch-1.0 -q \
    udpsrc address=127.0.0.1 port="$PORT" caps="$RTP_CAPS" \
    '!' rtpjitterbuffer latency=100 \
    '!' "${DECODE_STEPS[@]}" \
    '!' videoconvert '!' ximagesink sync=false
